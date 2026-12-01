"""Controlled packaging/policy fixtures, never installed Windows or simulator acceptance."""
import copy
import json
import os
from pathlib import Path
import shutil
import subprocess
import struct
import sys
import tempfile
import unittest
from unittest import mock
from types import SimpleNamespace

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / 'scripts/release'))
import beta_release_081 as beta
import beta_checklist_080 as checklist

SOURCE = 'a' * 40


class Beta081PolicyTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)

    def test_metadata_and_accepted_old_recipes_keep_their_separate_source_identity(self):
        self.assertEqual('0.8.1-beta.1', beta.identity()['version'])
        self.assertEqual('beta081', beta.identity()['profile'])
        self.assertEqual('0.8.0-beta.1', beta.previous.identity()['version'])
        self.assertEqual('0.7.0', beta.release.identity()['version'])
        for name in ['build/Beta080.props', 'scripts/release/Build-080BetaCandidate.ps1',
                     'scripts/build/Publish-080BetaCompanion.ps1', 'scripts/installer/AeroScienceBeta080.iss',
                     'scripts/release/beta_release_080.py', 'scripts/release/private_validation_080.py', 'scripts/release/package_release.py']:
            original = subprocess.check_output(['git', 'show', beta.BASELINE + ':' + name], cwd=ROOT)
            # Git for Windows may check text out with CRLF; compare the original
            # committed source as the existing protected-recipe tests do.
            self.assertEqual(original.replace(b'\r\n', b'\n'), (ROOT / name).read_bytes().replace(b'\r\n', b'\n'), name)

    def test_actual_msbuild_identity_keeps_locked_package_version_and_rejects_mixed_profiles(self):
        command = ['dotnet', 'msbuild', 'src/AeroScience.Engine/AeroScience.Engine.csproj', '-nologo', '-p:AeroScienceBeta081=true']
        result = subprocess.run(command + ['-getProperty:Version,AssemblyVersion,FileVersion,PackageVersion,ReleaseChannel'], cwd=ROOT, capture_output=True, text=True, timeout=60)
        self.assertEqual(0, result.returncode, result.stderr + result.stdout)
        props = json.loads(result.stdout)['Properties']
        self.assertEqual(dict(Version='0.8.1-beta.1', AssemblyVersion='0.8.1.0', FileVersion='0.8.1.1', PackageVersion='0.7.0', ReleaseChannel='beta'), props)
        for flag in ('AeroScienceValidation', 'AeroScienceBeta080', 'AeroScienceCandidate081'):
            result = subprocess.run(command + ['-target:ValidateBeta081Identity', '-p:' + flag + '=true'], cwd=ROOT, capture_output=True, text=True, timeout=60)
            self.assertNotEqual(0, result.returncode)
            self.assertIn('Beta081 cannot be combined', result.stdout + result.stderr)

    def test_source_guard_uses_current_development_history_and_refuses_dirty_wrong_branch_or_sha(self):
        def git(*args):
            return subprocess.check_output(['git', '-C', str(self.root), *args], text=True, stderr=subprocess.DEVNULL).strip()
        git('init', '-b', 'develop/v0.8.1')
        git('config', 'user.name', 'Disposable fixture')
        git('config', 'user.email', 'fixture@example.invalid')
        (self.root / 'source').write_text('original')
        git('add', 'source')
        git('commit', '-m', 'fixture')
        source = git('rev-parse', 'HEAD')
        with mock.patch.object(beta, 'BASELINE', source), mock.patch.object(beta.candidate, 'BASELINE', source):
            beta.source_check(source, self.root)
            with self.assertRaises(ValueError): beta.source_check('f' * 40, self.root)
            (self.root / 'source').write_text('dirty')
            with self.assertRaises(ValueError): beta.source_check(source, self.root)
            git('restore', 'source')
            git('switch', '-c', 'main')
            beta.source_check(source, self.root)
            git('switch', '-c', 'feature/unrelated')
            with self.assertRaises(ValueError): beta.source_check(source, self.root)
            git('switch', '--detach', source)
            beta.source_check(source, self.root)

    def test_fresh_build_output_refuses_existing_attempts_nested_builds_and_original_data(self):
        with mock.patch.object(beta.native, 'protected_roots', return_value=[self.root / 'original-data']):
            path = self.root / 'Beta081-fresh'
            self.assertEqual(path, beta.safe_output(path, repo=self.root / 'source', sdk=self.root / 'sdk'))
            path.mkdir()
            with self.assertRaises(ValueError): beta.safe_output(path)
            with self.assertRaises(ValueError): beta.safe_output(path / 'Beta081-nested')
            with self.assertRaises(ValueError): beta.safe_output(self.root / 'Beta080-wrong')
            protected = self.root / 'original-data'
            protected.mkdir()
            with self.assertRaises(ValueError): beta.safe_output(protected / 'Beta081-invalid')
            self.assertEqual([], list(protected.iterdir()))
            (self.root / 'AeroScience.exe').write_bytes(b'EXISTING APP FIXTURE')
            with self.assertRaises(ValueError): beta.safe_output(self.root / 'Beta081-inside-app')

    def test_publication_paths_cannot_reuse_or_merge_output_trees(self):
        attempt = self.root / 'Beta081-disposable'
        attempt.mkdir()
        app, intermediate = attempt / 'application', attempt / 'intermediate'
        with mock.patch.object(beta.native, 'protected_roots', return_value=[]):
            beta.publication_paths(app, intermediate)
            with self.assertRaises(ValueError): beta.publication_paths(app, app / 'obj')
            app.mkdir()
            with self.assertRaises(ValueError): beta.publication_paths(app, intermediate)

    def test_native_technical_projection_does_not_change_originals_or_admit_test_launchers_and_databases(self):
        import test_release_flow as flow
        fixture = flow.ReleaseFlowTests()
        fixture.setUp()
        self.addCleanup(fixture.tearDown)
        helper = fixture.published / 'LidarRuntime/AeroScience.LidarReader.exe'
        helper.parent.mkdir()
        helper.write_bytes(b'SYNTHETIC decoder compartment; native verification is separate')
        original = beta.inventory(fixture.published)
        beta.windows_payload(fixture.published)
        self.assertEqual(original, beta.inventory(fixture.published))
        for name in ('unexpected.exe', 'AeroScience.TestHost.dll', 'missions.db', 'settings.json'):
            bad = fixture.published / name
            bad.write_bytes(b'UNEXPECTED OWNER/DEVELOPER FIXTURE')
            with self.assertRaises(ValueError): beta.windows_payload(fixture.published)
            bad.unlink()
        self.assertEqual(original, beta.inventory(fixture.published))

    def test_complete_installer_source_requires_exact_successful_full_ci(self):
        good = {'schema': beta.SCHEMA_PREFIX + '-ci-1', 'source_commit': SOURCE, 'scope': 'full', 'conclusion': 'success',
                'passed_jobs': ['linux', 'windows-companion', 'organization-deployment']}
        self.assertTrue(beta.valid_ci(good, SOURCE))
        for patch in ({'source_commit': 'b' * 40}, {'conclusion': 'failure'}, {'scope': 'fast'},
                      {'passed_jobs': ['linux']}, {'schema': 'aeroscience-beta080-ci-1'}):
            self.assertFalse(beta.valid_ci({**good, **patch}, SOURCE))
        with self.assertRaises(ValueError): beta.seal(self.root, SOURCE)  # No actual Windows payload/proof.

    def test_basic_acceptance_starts_untried_and_never_inherits_long_or_historic_passes(self):
        value = beta.acceptance(SOURCE, '1' * 64, '2' * 64)
        self.assertEqual(set(beta.REQUIRED), set(value['tests']))
        self.assertTrue(all(row['outcome'] == 'Not Tested' for row in value['tests'].values()))
        self.assertIn('xplane-validation', value['deferred_beta_testing'])
        self.assertFalse(value['publication_approved'])

    def test_installer_recipe_confines_reinstall_to_its_verified_own_identity_and_retains_data(self):
        recipe = beta.RECIPE.read_text(encoding='utf-8-sig')
        self.assertIn('AppId={{A081B101-37B0-4F61-9B2E-E89E876D516B}', recipe)
        self.assertNotIn('CA565DF9-FB90-4F3F-A013-351265D05DF0', recipe)
        for guard in ('SameBetaInstall', 'NoReparseAncestors', 'RegistryConflicts', 'unins000.exe',
                      'AeroScience-Beta-v0.8.0', 'Programs\\AeroScience-Beta-v0.8.0', 'AeroScience-Beta-v0.8.1',
                      'AeroScience-Candidate-v0.8.1', 'Local\\AeroScience.Desktop'):
            self.assertIn(guard, recipe)
        self.assertIn('Source: "{#SourcePath}\\BETA081-INSTALL.ini"; DestDir: "{app}"; Flags: ignoreversion', recipe)
        marker = beta.INSTALL_MARKER.read_text(encoding='utf-8-sig')
        self.assertEqual('[AeroScienceBeta081]\nProduct=A081B101-37B0-4F61-9B2E-E89E876D516B\nVersion=0.8.1-beta.1\n', marker)
        self.assertNotIn('[INI]', recipe)
        self.assertNotIn('[UninstallDelete]', recipe)
        self.assertNotIn('uninsdeletekey', recipe)
        self.assertIn('CloseApplications=no', recipe)
        self.assertIn('RestartApplications=no', recipe)

    def test_builder_requires_genuine_sdk_authorization_native_signatures_and_exact_ci_before_seal(self):
        script = (ROOT / 'scripts/release/Build-081BetaCandidate.ps1').read_text(encoding='utf-8-sig')
        publisher = (ROOT / 'scripts/build/Publish-081BetaCompanion.ps1').read_text(encoding='utf-8-sig')
        for guard in ('RuntimeRedistributionConfirmed', 'Assert-SdkInputs', 'Verify-And-Seal-Beta-Payload',
                      'Get-AuthenticodeSignature', 'Get-InnoSetupCompilerVersion', 'Exact-Full-CI', '-AllowUnsignedBeta'):
            self.assertIn(guard, script + publisher)
        for proof in ('--locked-mode', '--profile-probe-beta081', '--beta081-startup', 'decoder-probe', 'native_integrity'):
            self.assertIn(proof, publisher)
        self.assertNotIn('Start-Process', script + publisher)
        self.assertNotIn('Stop-Process', script + publisher)
        self.assertNotIn('gh release create', script + publisher)


class Beta081ToolbarTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.temp = tempfile.TemporaryDirectory()
        cls.stage = Path(cls.temp.name) / 'stage'
        beta.stage_toolbar(cls.stage, SOURCE)
        result = subprocess.run(['node', str(ROOT / 'scripts/build/native-javascript.mjs'), str(cls.stage)], cwd=ROOT, capture_output=True, text=True, timeout=60)
        if result.returncode: raise RuntimeError(result.stderr)

    @classmethod
    def tearDownClass(cls): cls.temp.cleanup()

    def fixture(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        package = Path(temp.name) / beta.PACKAGE
        shutil.copytree(self.stage / 'PackageSources', package)
        (package / 'InGamePanels/aeroscience_beta_v081_panel.xml').unlink()
        (package / 'InGamePanels/aeroscience_beta_v081_panel.spb').write_bytes(b'SYNTHETIC SDK VALIDATOR FIXTURE; NOT A SIMULATOR PACKAGE\0' * 2)
        (package / 'manifest.json').write_text(json.dumps(dict(title=beta.TITLE, package_version='0.8.1', dependencies=[], content_type='MISC', minimum_game_version='1.9.24.0')))
        rows = [{'path': name.lower().replace('/', '\\'), 'size': (package / name).stat().st_size, 'date': 134393570110000000}
                for name in beta.inventory(package) if name != 'manifest.json']
        (package / 'layout.json').write_text(json.dumps(dict(content=rows)))
        return package

    def test_original_classic_script_compiles_to_es2017_and_has_only_exact_new_beta_authority(self):
        panel = self.stage / 'PackageSources/html_ui/InGamePanels' / beta.PANEL
        script = (panel / 'AeroScience.js').read_text(encoding='utf-8-sig')
        for text in ('AeroScience.Beta.0_8_1.Command.v1', 'AeroScience.Beta.0_8_1.Reply.v1', 'betaSource: "' + SOURCE + '"', 'betaVersion: "0.8.1-beta.1"'):
            self.assertIn(text, script)
        for old in ('validationSource:', 'validationInstance:', 'AeroScience.Beta.0_8_0.', 'AeroScience.Command.v1'):
            self.assertNotIn(old, script)
        self.assertEqual('ES2017', beta.read(self.stage / 'native-javascript.json')['target'])
        self.assertIn('Version="0.8.1"', (self.stage / 'PackageDefinitions' / (beta.PACKAGE + '.xml')).read_text(encoding='utf-8-sig'))
        self.assertFalse(list(self.stage.rglob('*.spb')))
        self.assertEqual('0.8.0-beta.1', beta.previous.VERSION)

    def test_windows_layout_case_and_separator_variations_do_not_rewrite_sdk_bytes(self):
        package = self.fixture()
        before = beta.inventory(package)
        self.assertEqual(before, beta.community(package, SOURCE))
        self.assertEqual(before, beta.inventory(package))

    def test_sdk_size_date_path_and_unindexed_bytes_are_checked_independently(self):
        package = self.fixture()
        layout = package / 'layout.json'
        original = beta.read(layout)
        for patch in ({'size': True}, {'size': -1}, {'date': 0}, {'date': True},
                      {'path': '../escape'}, {'path': 'C:/escape'}, {'path': '/escape'}, {'path': 'missing/file'}):
            changed = copy.deepcopy(original)
            changed['content'][0].update(patch)
            layout.write_text(json.dumps(changed))
            with self.assertRaises(ValueError): beta.community(package, SOURCE)
        layout.write_text(json.dumps(original))
        (package / 'unindexed-file').write_bytes(b'EXTRA FIXTURE')
        with self.assertRaises(ValueError): beta.community(package, SOURCE)

    def test_foreign_companion_version_source_and_native_catalog_tampering_are_refused(self):
        package = self.fixture()
        with self.assertRaises(ValueError): beta.community(package, 'b' * 40)
        manifest = beta.read(package / 'manifest.json')
        manifest['package_version'] = '0.8.0'
        (package / 'manifest.json').write_text(json.dumps(manifest))
        with self.assertRaises(ValueError): beta.community(package, SOURCE)
        def data(path):
            text = path.read_text(encoding='utf-8-sig')
            return json.JSONDecoder().raw_decode(text[text.index('=') + 1:].lstrip())[0]
        original_read = Path.read_text
        def windows_default(path, encoding=None, errors=None):
            return original_read(path, encoding=encoding or 'cp1252', errors=errors)
        # Exercise the real accented catalogs with Windows' legacy default even
        # on UTF-8 hosts. Explicit UTF-8 must preserve every version/hash check.
        with mock.patch.object(Path, 'read_text', autospec=True, side_effect=windows_default):
            projected = data(self.stage / 'PackageSources/html_ui/InGamePanels' / beta.PANEL / 'AeroScience.LocaleData.js')
            full = data(ROOT / 'src/AeroScience.Engine/wwwroot/i18n/catalog.generated.js')
            beta.locale_projection(projected, full)
            projected['catalogs']['de-DE']['version'] = -1
            with self.assertRaises(ValueError): beta.locale_projection(projected, full)


class Beta081AcceptanceTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.addCleanup(mock.patch.stopall)
        self.ci = dict(schema=beta.SCHEMA_PREFIX + '-ci-1', source_commit=SOURCE, scope='full', conclusion='success',
                       passed_jobs=['linux', 'windows-companion', 'organization-deployment'])
        mock.patch.object(beta, 'verify_installer', return_value=dict(installer_sha256='1' * 64, full_ci=self.ci)).start()
        mock.patch.object(beta, 'sha', return_value='2' * 64).start()

    def entry(self, key='toolbar', notes='Actual observation in a SYNTHETIC policy fixture only.'):
        return dict(id=key, outcome='Passed', notes=notes, revision=None)

    def test_existing_graphical_checklist_uses_distinct_source_bound_beta081_append_only_events(self):
        view = checklist.state(self.root, SOURCE, '2' * 64, beta=beta)
        self.assertEqual(set(beta.REQUIRED), {row['id'] for row in view['rows']})
        self.assertTrue(all(row['outcome'] == 'Not Tested' for row in view['rows']))
        checklist.save(self.root, SOURCE, '2' * 64, dict(entries=[self.entry()], observed=True), beta=beta)
        paths = list((self.root / 'Acceptance-Events').glob('*.json'))
        self.assertEqual(1, len(paths))
        self.assertEqual(beta.SCHEMA_PREFIX + '-observation-1', beta.read(paths[0])['schema'])
        with self.assertRaises(ValueError): checklist.save(self.root, SOURCE, '2' * 64, dict(entries=[self.entry()], observed=True), beta=beta)

    def test_bulk_invalid_observations_cannot_inherit_passes_or_write_partial_history(self):
        for request in (dict(entries=[self.entry(), self.entry('privacy', 'yes')], observed=True),
                        dict(entries=[self.entry('endurance')], observed=True), dict(entries=[self.entry()], observed=False)):
            with self.assertRaises(ValueError): checklist.save(self.root, SOURCE, '2' * 64, request, beta=beta)
        self.assertFalse(list((self.root / 'Acceptance-Events').glob('*.json')))
        with self.assertRaises(ValueError): checklist.save(self.root, SOURCE, '2' * 64, dict(entries=[self.entry('installer')], observed=True), beta=beta)

    def test_distribution_needs_all_short_observations_and_blocks_critical_or_wrong_source_results(self):
        original = beta.acceptance(SOURCE, '1' * 64, '2' * 64)
        path = self.root / 'observed.json'
        path.write_text(json.dumps(original))
        self.assertFalse(beta.readiness(self.root, SOURCE, path)['distribution_ready'])
        for row in original['tests'].values(): row.update(outcome='Passed', personally_observed=True, notes='SYNTHETIC policy assertion, not actual installed acceptance.')
        path.write_text(json.dumps(original))
        self.assertTrue(beta.readiness(self.root, SOURCE, path)['distribution_ready'])
        original['critical_defects'] = ['SYNTHETIC research-integrity failure']
        path.write_text(json.dumps(original))
        self.assertFalse(beta.readiness(self.root, SOURCE, path)['distribution_ready'])
        original['source_commit'] = 'b' * 40
        path.write_text(json.dumps(original))
        with self.assertRaises(ValueError): beta.readiness(self.root, SOURCE, path)

    def test_required_rows_cannot_be_removed_or_failed_but_untested_long_matrix_stays_deferred(self):
        value = beta.acceptance(SOURCE, '1' * 64, '2' * 64)
        for row in value['tests'].values(): row.update(outcome='Passed', personally_observed=True, notes='SYNTHETIC policy assertion, not actual installed acceptance.')
        value['tests']['privacy']['outcome'] = 'Failed'
        path = self.root / 'observed.json'
        path.write_text(json.dumps(value))
        self.assertFalse(beta.readiness(self.root, SOURCE, path)['distribution_ready'])
        value['tests'].pop('privacy')
        path.write_text(json.dumps(value))
        with self.assertRaises(ValueError): beta.readiness(self.root, SOURCE, path)


class Beta081InstalledBindingTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.candidate = self.root / 'candidate'
        self.installed = self.root / 'installed'
        (self.installed / 'application').mkdir(parents=True)
        image = bytearray(2048)
        image[:2] = b'MZ'
        struct.pack_into('<I', image, 60, 128)
        image[128:132] = b'PE\0\0'
        (self.installed / 'unins000.exe').write_bytes(image)
        (self.installed / 'application/fixture.txt').write_text('SYNTHETIC installed byte binding only')
        shutil.copyfile(beta.INSTALL_MARKER, self.installed / 'BETA081-INSTALL.ini')
        for name in beta.GUIDES:
            shutil.copyfile(beta.DOCS / name, self.installed / name)
        self.files = {'application/fixture.txt': beta.sha(self.installed / 'application/fixture.txt'),
                      **{name: beta.sha(self.installed / name) for name in beta.GUIDES}}
        self.registry = mock.MagicMock(REG_SZ=1, HKEY_CURRENT_USER=1)
        self.registry.QueryValueEx.return_value = (str(self.installed), 1)
        self.addCleanup(mock.patch.stopall)
        mock.patch.dict(sys.modules, winreg=self.registry).start()
        mock.patch.object(beta, 'os', SimpleNamespace(name='nt', path=os.path)).start()
        mock.patch.object(beta, 'verify_installer', return_value={'files': self.files,
                          'ownership_marker_sha256': beta.sha(beta.INSTALL_MARKER)}).start()
        self.native = mock.patch.object(beta, 'native_integrity').start()

    def test_installed_binding_requires_registry_owned_marker_uninstaller_and_exact_bytes(self):
        beta.verify_installed(self.candidate, self.installed, SOURCE)
        self.native.assert_called_once_with(self.installed / 'application', execute=True)
        (self.installed / 'application/fixture.txt').write_text('CHANGED INSTALLED FIXTURE')
        with self.assertRaises(ValueError): beta.verify_installed(self.candidate, self.installed, SOURCE)

    def test_build_payload_foreign_registration_and_foreign_marker_cannot_pass_as_an_installation(self):
        with self.assertRaises(ValueError): beta.verify_installed(self.installed, self.installed, SOURCE)
        self.registry.QueryValueEx.return_value = (str(self.root / 'old-beta'), 1)
        with self.assertRaises(ValueError): beta.verify_installed(self.candidate, self.installed, SOURCE)
        self.registry.QueryValueEx.return_value = (str(self.installed), 1)
        (self.installed / 'BETA081-INSTALL.ini').write_text('[AeroScienceBeta081]\nProduct=FOREIGN\nVersion=0.8.0-beta.1\n')
        with self.assertRaises(ValueError): beta.verify_installed(self.candidate, self.installed, SOURCE)
        self.native.assert_not_called()

    def test_matching_marker_fields_cannot_hide_altered_installed_ownership_bytes(self):
        marker = self.installed / 'BETA081-INSTALL.ini'
        marker.write_bytes(marker.read_bytes() + b'\n[Unexpected]\nChanged=true\n')
        with self.assertRaisesRegex(ValueError, 'marker bytes differ'):
            beta.verify_installed(self.candidate, self.installed, SOURCE)
        self.native.assert_not_called()

if __name__ == '__main__': unittest.main()
