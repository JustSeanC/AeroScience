"""v0.8.1 tester policy over the existing beta/SDK/runtime verification architecture.

No tag, release, installation, migration, signing or network source download is performed.
"""
import argparse
import configparser
import json
import os
from pathlib import Path, PurePosixPath, PureWindowsPath
import re
import shutil
import subprocess
import sys
import tempfile
import uuid
import xml.etree.ElementTree as ET

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / 'scripts/build'))
import candidate_081 as candidate
import beta_release_080 as previous

native, release = previous.native, previous.release
require, read, sha, inventory, write = previous.require, previous.read, previous.sha, previous.inventory, previous.write
imports, locale_projection, runtime_disclosure = previous.imports, previous.locale_projection, previous.runtime_disclosure
VERSION, PROFILE, TITLE = '0.8.1-beta.1', 'beta081', 'AeroScience v0.8.1 Beta 1'
PACKAGE, PANEL = 'aeroscience-beta-v0-8-1-toolbar', 'AeroScienceBetaV081'
SETUP, RECEIPT, BUILD = 'AeroScience-Setup-v' + VERSION + '.exe', 'BETA081-PAYLOAD.json', 'BETA081-INSTALLER.json'
SCHEMA_PREFIX = 'aeroscience-beta081'
BASELINE = 'ea15535c39af47f6456a10c39edd69ab99af8a9a'
RECIPE = ROOT / 'scripts/installer/AeroScienceBeta081.iss'
INSTALL_MARKER = ROOT / 'scripts/installer/BETA081-INSTALL.ini'
DOCS = ROOT / 'docs/beta/v0.8.1-beta.1'
GUIDES = ('START-HERE.html', 'INSTALL-NOTES.txt', 'KNOWN-ISSUES.md', 'TEST-CARDS.md', 'RELEASE-NOTES.md')
REQUIRED = {
    'identity': 'Window/About shows v0.8.1 Beta 1; installer, source and checksum match this receipt',
    'installer': 'Fresh Windows x64 installation and Verify installed files succeed; no developer tools needed to run',
    'coexistence': 'Existing standard/v0.8.0 apps, settings, Library, research and Community packages remain unchanged',
    'reinstall': 'Reinstall this beta in its own registered folder; its disposable settings/results survive; unrelated folders are refused',
    'selection': 'Choose each simulator in Settings and restart; active choice matches; missing simulator stays honestly offline',
    'toolbar': 'Matching beta toolbar works in actual MSFS; wrong source/version is refused; older packages stay intact',
    'recording-science': 'Short flight in an available named simulator: record-only and independent science pause/resume/end work',
    'results': 'Saved flight source/aircraft/receipt basis remain correct after restart; original versus external/derived evidence is clear',
    'privacy': 'No implicit source downloads, archive adoption, sharing, uploads or update offers; review diagnostics manually',
    'uninstall': 'Uninstall beta application only; its research and older installations remain; reinstall can reopen disposable beta data',
}
DEFERRED = {
    **previous.DEFERRED,
    'xplane-validation': 'Named X-Plane builds/aircraft, mapping, geometry, time/epoch transitions and complete P06 scientific acceptance',
    'source-matrix': 'Full genuine satellite/DEM/LiDAR/provider/CRS/datum and organization-receiver matrix',
}


def identity():
    props = ET.parse(ROOT / 'build/Beta081.props')
    require(all(props.findtext('.//' + key) == value for key, value in {
        'Version': VERSION, 'AssemblyVersion': '0.8.1.0', 'FileVersion': '0.8.1.1',
        'ReleaseChannel': 'beta', 'Product': TITLE, 'PackageVersion': '0.7.0'}.items()), 'Beta081 compiled identity differs.')
    return dict(version=VERSION, package_version='0.8.1', channel='beta', profile=PROFILE, setup_name=SETUP, title=TITLE)


def source_check(source, repo=ROOT):
    candidate.source_check(source, repo)
    native.command(['git', '-C', repo, 'merge-base', '--is-ancestor', BASELINE, source])


def protected_roots():
    roots = list(native.protected_roots())
    if os.name == 'nt':
        local = Path(os.environ['LOCALAPPDATA'])
        roots += [local / n for n in ('Programs', 'AeroScience-Beta-v0.8.0', 'AeroScience-Beta-v0.8.1', 'AeroScience-Candidate-v0.8.1')]
    return roots


def safe_output(path, repo=ROOT, sdk=Path(r'C:\MSFS 2024 SDK')):
    require(Path(path).is_absolute(), 'Choose an absolute fresh Beta081-* build folder.')
    path = native.no_links(path)
    require(path.name.startswith('Beta081-') and not path.exists() and path.parent.is_dir(),
            'Use a new absolute Beta081-<timestamp> child of an existing build parent; preserve every earlier attempt.')
    for root in [repo, sdk, *protected_roots()]:
        require(not native.overlap(path, root), 'Build output overlaps source, SDK, Community, application or research data.')
    for parent in path.parents:
        require(not parent.name.startswith(('Beta081-', 'Beta080-', 'Candidate081-', 'Validation080-')),
                'Never nest inside an earlier build attempt.')
        require(parent.name.casefold() not in ('community', 'community2024', 'windows', 'program files', 'program files (x86)'),
                'Choose a dedicated build parent.')
        require(not any((parent / name).exists() for name in ('AeroScience.exe', 'build-info.json', BUILD, RECEIPT)),
                'Do not build inside an installation or earlier payload.')
    return path


def preflight(source, sdk, approval, output, confirmed=False):
    # Only the version-specific source/output identities differ. Every native SDK,
    # compiler, authorization, loader, export, lock, disk and process probe is reused.
    source_check(source)
    safe_output(output, sdk=sdk)
    shim = Path(output).parent / ('Validation080-Beta081Preflight-' + uuid.uuid4().hex)
    proof = native.preflight(ROOT, source, sdk, approval, shim, confirmed)
    for check in proof['checks']:
        if check['name'] == 'source':
            source_check(source)
            check.update(outcome='Passed', evidence=source)
            check.pop('next_action', None)
        elif check['name'] == 'output-isolation':
            check.update(outcome='Passed', evidence=str(safe_output(output, sdk=sdk)))
            check.pop('next_action', None)
    proof.update(profile=PROFILE, version=VERSION, ready=all(c['outcome'] == 'Passed' for c in proof['checks']))
    return proof


def publication_paths(app, intermediate):
    app, intermediate = native.no_links(app), native.no_links(intermediate)
    for path in (app, intermediate):
        require(path.is_absolute() and not path.exists(), 'Publication needs fresh absolute output trees.')
        for protected in [*protected_roots(), Path(r'C:\MSFS 2024 SDK')]:
            require(not native.overlap(path, protected), 'Publication overlaps protected application/data/SDK.')
        if native.overlap(path, ROOT):
            require(path.is_relative_to(ROOT / 'artifacts/beta081-structural'), 'Only the explicit beta081 CI structural lane may publish inside source.')
        require(any(p.name.startswith('Beta081-') for p in path.parents)
                or path.is_relative_to(ROOT / 'artifacts/beta081-structural'),
                'Use a fresh Beta081-* attempt or the explicit CI-only beta081-structural lane.')
    require(not native.overlap(app, intermediate), 'Application and intermediate outputs must be separate siblings.')


def stage_toolbar(stage, source):
    # Existing full beta staging supplies SDK bootstrap, maps, geography, accents,
    # native locales and original command logic. Only this generated namespace changes.
    previous.stage_toolbar(stage, source)
    replacements = [(previous.PACKAGE, PACKAGE), (previous.PANEL, PANEL), (previous.TITLE, TITLE),
                    (previous.VERSION, VERSION), ('beta080', PROFILE), ('BETA_V080', 'BETA_V081'),
                    ('beta_v080', 'beta_v081'), ('beta-v080', 'beta-v081'), ('Beta.0_8_0.', 'Beta.0_8_1.')]
    for path in Path(stage).rglob('*'):
        if not path.is_file() or path.suffix not in ('.js', '.html', '.css', '.xml', '.json'):
            continue
        if path.name in ('AeroScience.Geography.js', 'geography-provenance.json'):
            continue
        text = path.read_text(encoding='utf-8-sig')
        for old, new in replacements:
            text = text.replace(old, new)
        if path.name == 'toolbar-compatibility.json':
            data = json.loads(text)
            data.update(profile=PROFILE, applicationVersion=VERSION, minimumCompanionVersion='0.8.1', channel='beta', sourceCommit=source)
            text = json.dumps(data, ensure_ascii=False)
        if path.parent.name == 'PackageDefinitions':
            text = text.replace('Version="0.8.0"', 'Version="0.8.1"')
        path.write_text(text, encoding='utf-8', newline='\n')
    for old, new in [('PackageDefinitions/' + previous.PACKAGE + '.xml', 'PackageDefinitions/' + PACKAGE + '.xml'),
                     ('PackageSources/InGamePanels/aeroscience_beta_v080_panel.xml', 'PackageSources/InGamePanels/aeroscience_beta_v081_panel.xml'),
                     ('PackageSources/html_ui/InGamePanels/' + previous.PANEL, 'PackageSources/html_ui/InGamePanels/' + PANEL),
                     ('PackageSources/html_ui/icons/toolbar/ICON_AEROSCIENCE_BETA_V080.svg', 'PackageSources/html_ui/icons/toolbar/ICON_AEROSCIENCE_BETA_V081.svg')]:
        (Path(stage) / old).rename(Path(stage) / new)


def community(folder, source):
    found = inventory(folder)
    index = {name.casefold(): name for name in found}
    require({'manifest.json', 'layout.json'} <= index.keys(), 'Genuine SDK manifest/layout required.')
    def actual(name):
        require(name.casefold() in index, 'Missing SDK file: ' + name)
        return folder / index[name.casefold()]
    manifest = read(actual('manifest.json'))
    require(manifest.get('title') == TITLE and manifest.get('package_version') == '0.8.1'
            and manifest.get('dependencies') == [] and str(manifest.get('content_type', '')).upper() == 'MISC'
            and re.fullmatch(r'\d+\.\d+\.\d+(?:\.\d+)?', manifest.get('minimum_game_version', '')),
            'Wrong beta081 SDK manifest/identity.')
    declared = set()
    for row in read(actual('layout.json'))['content']:
        name = row['path'].replace('\\', '/')
        path, key = PurePosixPath(name), name.casefold()
        require(name and not path.is_absolute() and not PureWindowsPath(name).drive and '..' not in path.parts
                and path.as_posix() == name and key not in declared and key != 'layout.json', 'Unsafe/duplicate SDK layout path.')
        require(type(row['size']) is int and row['size'] == actual(name).stat().st_size
                and type(row['date']) is int and row['date'] > 0, 'SDK layout size/date differs: ' + name)
        declared.add(key)
    require(index.keys() - {'layout.json', 'manifest.json'} <= declared, 'SDK output has unindexed bytes.')
    panel = 'html_ui/InGamePanels/' + PANEL + '/'
    descriptor = read(actual(panel + 'toolbar-compatibility.json'))
    require(all(descriptor.get(k) == v for k, v in dict(protocol=1, profile=PROFILE, applicationVersion=VERSION,
            minimumCompanionVersion='0.8.1', channel='beta', sourceCommit=source).items())
            and 'validationInstance' not in descriptor, 'Foreign toolbar source/version/profile.')
    binary = actual('InGamePanels/aeroscience_beta_v081_panel.spb').read_bytes()
    require(len(binary) > 32 and not binary.lstrip().startswith((b'<', b'{')), 'Actual SDK-compiled SPB registration is required.')
    script = actual(panel + 'AeroScience.js').read_text(encoding='utf-8-sig')
    require(all(v in script for v in ('AeroScience.Beta.0_8_1.Command.v1', 'AeroScience.Beta.0_8_1.Reply.v1'))
            and re.search(r'\bbetaSource\s*:\s*"' + source + '"', script)
            and re.search(r'\bbetaVersion\s*:\s*"' + re.escape(VERSION) + '"', script)
            and not re.search(r'\bvalidation(?:Source|Instance)\s*:', script)
            and 'AeroScience.Beta.0_8_0.' not in script and 'AeroScience.Command.v1' not in script,
            'Toolbar command authority is not this exact beta.')
    require('panel-id="PANEL_AEROSCIENCE_BETA_V081"' in actual(panel + 'AeroScience.html').read_text(encoding='utf-8-sig'), 'Native TemplateElement identity missing.')
    require(sha(actual('html_ui/icons/toolbar/ICON_AEROSCIENCE_BETA_V081.svg')) == sha(ROOT / 'assets/branding/orbital-arc-toolbar-white.svg'), 'Approved native toolbar icon differs.')
    for name in ('AeroScience.I18n.js', 'AeroScience.LocaleData.js', 'AeroScience.LocaleFormat.js', 'AeroScience.Map.js', 'AeroScience.Geography.js', 'geography-provenance.json', 'AeroScience.FlightStatus.js', 'AeroScience.css'):
        actual(panel + name)
    return found


def native_integrity(folder, execute=False, require_sdk=True):
    identity()
    inventory(folder)  # Refuse linked/reparse/case-alias children before reading proofs.
    info, proof = read(folder / 'build-info.json'), read(folder / 'compiled-profile.json')
    source = info.get('source_commit', '')
    require(all(info.get(k) == v for k, v in dict(profile=PROFILE, version=VERSION, channel='beta', target='win-x64', source_dirty=False).items())
            and re.fullmatch('[0-9a-f]{40}', source), 'Only the clean explicit beta081 graph can ship.')
    require(all(proof.get(k) == v for k, v in dict(profile=PROFILE, version=VERSION, channel='beta', source_commit=source,
            port=5092, mutex=r'Local\AeroScience.Desktop', cookie='AeroScience.Beta.0_8_1.Session',
            command_event='AeroScience.Beta.0_8_1.Command.v1', reply_event='AeroScience.Beta.0_8_1.Reply.v1').items()), 'Compiled beta081 profile differs.')
    require(proof.get('configuration_directory', '').replace('\\', '/').endswith('/AeroScience-Beta-v0.8.1'), 'Beta081 writable profile differs.')
    required = {'AeroScience', 'AeroScience.Engine', 'AeroScience.Missions', 'AeroScience.Shared', 'AeroScience.Telemetry', 'AeroScience.XPlane', 'AeroScience.SimConnect'}
    require(isinstance(proof.get('assemblies'), dict) and set(proof['assemblies']) == required, 'The exact shared runtime/adapter assembly proof is required.')
    for name, value in proof['assemblies'].items():
        require(sha(folder / (name + '.dll')) == value, 'A published assembly changed after metadata verification.')
    require(proof.get('engine_sha256') == sha(folder / 'AeroScience.Engine.dll'), 'The published engine differs from its inspected assembly.')
    require(proof.get('desktop_sha256') == sha(folder / 'AeroScience.exe') and proof.get('desktop_file_version') == '0.8.1.1'
            and proof.get('desktop_product_version') == VERSION + '+' + source and proof.get('desktop_product_name') == TITLE,
            'Actual Windows executable version/source/product differs.')
    stamp, expected = read(folder / 'LidarRuntime/build.json'), native.lidar_source()
    decoder = folder / 'LidarRuntime/AeroScience.LidarReader.exe'
    require(stamp.get('source') == expected['source'] and stamp.get('upstreamCommit') == expected['upstreamCommit']
            and stamp.get('sha256') == sha(decoder) == proof.get('lidar_sha256') and proof.get('lidar_source') == expected['source'], 'Pinned native LiDAR source/bytes differ.')
    for name, original in [('LASzip.txt', 'native/lidar/laszip/COPYING.txt'), ('AUTHORS.txt', 'native/lidar/laszip/AUTHORS.txt'),
                           ('NOTICE.md', 'licenses/AeroScience.LidarReader.NOTICE.md'), ('source-policy.json', 'native/lidar/source-policy.json')]:
        require(sha(folder / 'LidarRuntime' / name) == sha(ROOT / original), 'Native license/NOTICE/source policy differs.')
    dependencies = read(folder / 'native-dependencies.json')
    policy = dependencies.get('signing_policy')
    require(policy in ('require-signed', 'allow-unsigned-beta'), 'Explicit signature policy required.')
    names = ['AeroScience.exe', 'LidarRuntime/AeroScience.LidarReader.exe'] + (['SimConnect.dll'] if require_sdk else [])
    allowed = {'kernel32.dll','user32.dll','advapi32.dll','ntdll.dll','ucrtbase.dll','vcruntime140.dll','vcruntime140_1.dll','msvcp140.dll','ws2_32.dll','bcrypt.dll','ole32.dll','oleaut32.dll','shell32.dll','secur32.dll','shlwapi.dll','version.dll','winmm.dll','imm32.dll','combase.dll','gdi32.dll'}
    for name in names:
        item = dependencies['files'][name]
        require(item.get('sha256') == sha(folder / name) and item.get('signature_status') in (['Valid'] if policy == 'require-signed' else ['Valid', 'NotSigned']), 'Native/executable signature policy or bytes differ.')
        if name != 'AeroScience.exe':
            actual = imports(folder / name)
            require(actual == sorted(n.lower() for n in item['imports']) and all(n in allowed or n.startswith(('api-ms-win-', 'ext-ms-win-')) for n in actual), 'Native dependencies differ or are unreviewed.')
    result = read(folder / 'lidar-check.json')
    reference = read(ROOT / 'tests/AeroScience.Tests/LidarOriginals/independent-reference.json')
    require(result.get('platform') == 'Windows' and result.get('points') == 34923 and result.get('raw_protocol_sha256') == reference['nativeProtocolSha256'], 'Actual retained genuine Windows LAZ validation is missing.')
    if execute:
        require(native.decoder_probe(decoder) == result, 'Repeated genuine decoder output differs.')
    startup = read(folder / 'startup-no-simconnect.json')
    require(all(startup.get(k) == v for k, v in dict(profile=PROFILE, source_commit=source, engine_sha256=proof['engine_sha256'],
            simconnect_present=False, selected='xplane12', api_denial='passed', offline_routes='passed', one_provider='passed', commbus_disabled='passed', clean_shutdown='passed').items()), 'Published-runtime X-Plane startup without native SimConnect is required.')
    deps = read(folder / 'AeroScience.deps.json')['libraries']
    require(all(any(n.startswith(adapter + '/') for n in deps) for adapter in ('AeroScience.XPlane', 'AeroScience.SimConnect')), 'Both managed adapters must remain packaged.')
    return expected


def windows_payload(folder):
    # Keep the protected old release guard byte-for-byte. Only the independently
    # verified native reader is omitted from its read-only technical projection.
    with tempfile.TemporaryDirectory(prefix='aeroscience-beta081-verify-') as work:
        shadow = Path(work)
        for name in inventory(folder):
            if name == 'LidarRuntime/AeroScience.LidarReader.exe':
                continue
            original, target = folder / name, shadow / name
            target.parent.mkdir(parents=True, exist_ok=True)
            try:
                os.link(original, target)
            except OSError:
                shutil.copyfile(original, target)
        release.validate_windows_payload(shadow, require_simconnect=True)


def payload(folder, source, execute=False):
    folder = native.no_links(folder)
    native_integrity(folder, execute)
    require(read(folder / 'build-info.json')['source_commit'] == source, 'Beta source differs.')
    windows_payload(folder)
    runtime_disclosure(folder)
    files = community(folder / 'Toolbar' / PACKAGE, source)
    sdk = read(folder / 'Toolbar/sdk-build.json')
    require(all(sdk.get(k) == v for k, v in dict(variant='toolbar-beta-081', version=VERSION, source_commit=source, source_dirty=False, sdk_contract='passed', files=files).items())
            and all(re.fullmatch('[0-9a-f]{64}', sdk.get(k, '')) for k in ('builder_sha256', 'sdk_header_sha256')), 'Matching genuine SDK/input provenance is required.')
    previous.validate_native_javascript(sdk.get('native_javascript'), files)
    original = ROOT / 'src/AeroScience.Engine/wwwroot/i18n'
    require(read(folder / 'wwwroot/i18n/locale-manifest.json') == read(original / 'locale-manifest.json')
            and sha(folder / 'wwwroot/i18n/catalog.generated.js') == sha(original / 'catalog.generated.js'), 'Bundled catalogs are stale.')
    def bundle(path):
        text = path.read_text(encoding='utf-8-sig')
        return json.JSONDecoder().raw_decode(text[text.index('=') + 1:].lstrip())[0]
    locale_projection(bundle(folder / 'Toolbar' / PACKAGE / 'html_ui/InGamePanels' / PANEL / 'AeroScience.LocaleData.js'), bundle(original / 'catalog.generated.js'))
    embedded = read(folder / 'compiled-profile.json')['presentation_resources']
    for name, relative in [('manifest', 'locale-manifest.json'), ('schema', 'message-schema.json')] + [(n, 'locales/' + n + '.json') for n in native.LOCALES]:
        require(sha(folder / 'wwwroot/i18n' / relative) == sha(original / relative) == embedded.get(name), 'Loose and embedded locales differ.')
    for name in ('LICENSE', 'THIRD-PARTY-NOTICES.md'):
        require(sha(folder / name) == sha(ROOT / name), 'Canonical license inventory differs.')
    return inventory(folder, (RECEIPT,))


def seal(folder, source):
    require(os.name == 'nt', 'Sealing needs real Windows publication/native execution.')
    source_check(source)
    value = {**identity(), 'schema': SCHEMA_PREFIX + '-payload-1', 'source_commit': source, 'files': payload(folder, source, True),
             'built_utc': native.utc(), 'installed_acceptance': 'Not Tested', 'publication_approved': False, 'stable_release_approved': False}
    write(folder / RECEIPT, value)
    return sha(folder / RECEIPT)


def verify(folder, source):
    value = read(folder / RECEIPT)
    require(value.get('schema') == SCHEMA_PREFIX + '-payload-1' and value.get('version') == VERSION and value.get('source_commit') == source
            and value.get('publication_approved') is False and value.get('files') == payload(folder, source), 'Beta payload receipt/source/bytes differ.')
    return value


def capture_ci(run_id, source):
    proof = previous.capture_ci(run_id, source)
    proof['schema'] = SCHEMA_PREFIX + '-ci-1'
    return proof


def valid_ci(proof, source):
    return proof.get('schema') == SCHEMA_PREFIX + '-ci-1' and proof.get('source_commit') == source and proof.get('scope') == 'full' and proof.get('conclusion') == 'success' \
        and {'linux', 'windows-companion', 'organization-deployment'} <= set(proof.get('passed_jobs', []))


def record_installer(folder, source, compiler, vc, tools_report, ci):
    require(os.name == 'nt', 'Installer recording requires actual Windows compiler/signature inspection.')
    from installer_release import pe
    source_check(source)
    verify(folder / 'payload/application', source)
    setup, tools, proof = folder / SETUP, read(tools_report), read(ci)
    pe(setup)
    pe(vc)
    require(valid_ci(proof, source), 'Full CI must pass on this exact installer source.')
    require(tools.get('compiler_sha256') == sha(compiler) and tools.get('compiler_version'), 'Actual Inno compiler evidence differs.')
    require(tools.get('vc_sha256') == sha(vc) and tools.get('vc_signature') == 'Valid' and 'Microsoft Corporation' in tools.get('vc_publisher', '')
            and tools.get('vc_architecture') == 'x64' and tools.get('vc_version'), 'A matching signed Microsoft VC v14 x64 prerequisite is mandatory.')
    policy = read(folder / 'payload/application/native-dependencies.json')['signing_policy']
    require(tools.get('setup_sha256') == sha(setup) and tools.get('setup_signature') in (['Valid'] if policy == 'require-signed' else ['Valid', 'NotSigned']), 'Installer bytes/signature do not satisfy the explicit beta policy.')
    for name in GUIDES:
        require(sha(folder / 'payload' / name) == sha(DOCS / name), 'Tester guide differs from this source.')
    value = {**identity(), 'schema': SCHEMA_PREFIX + '-installer-1', 'source_commit': source, 'installer_sha256': sha(setup),
             'payload_receipt_sha256': sha(folder / 'payload/application' / RECEIPT), 'files': inventory(folder / 'payload'),
             'compiler': tools, 'recipe_sha256': sha(RECIPE), 'ownership_marker_sha256': sha(INSTALL_MARKER),
             'signing_policy': policy, 'setup_signature': tools['setup_signature'],
             'full_ci': proof, 'installed_acceptance': 'Not Tested', 'publication_approved': False}
    write(folder / BUILD, value)
    with (folder / (SETUP + '.sha256')).open('x', encoding='ascii', newline='\n') as output:
        output.write(sha(setup) + '  ' + SETUP + '\n')
    write(folder / 'ACCEPTANCE.json', acceptance(source, sha(setup), sha(folder / BUILD)))
    verify_installer(folder, source)
    return value


def verify_installer(folder, source):
    from installer_release import pe
    value = read(folder / BUILD)
    pe(folder / SETUP)
    require(all(value.get(k) == v for k, v in dict(schema=SCHEMA_PREFIX + '-installer-1', version=VERSION, channel='beta', profile=PROFILE, source_commit=source, publication_approved=False).items()), 'Foreign installer receipt/source/version.')
    tools = value.get('compiler', {})
    policy = read(folder / 'payload/application/native-dependencies.json')['signing_policy']
    require(value.get('signing_policy') == policy and value.get('setup_signature') == tools.get('setup_signature')
            and value.get('setup_signature') in (['Valid'] if policy == 'require-signed' else ['Valid', 'NotSigned'])
            and tools.get('vc_signature') == 'Valid' and 'Microsoft Corporation' in tools.get('vc_publisher', '') and tools.get('vc_architecture') == 'x64', 'Installer/prerequisite signature policy changed.')
    require(value.get('installer_sha256') == sha(folder / SETUP) == tools.get('setup_sha256')
            and (folder / (SETUP + '.sha256')).read_text(encoding='ascii').strip() == sha(folder / SETUP) + '  ' + SETUP, 'Installer bytes/checksum differ.')
    require(value.get('recipe_sha256') == sha(RECIPE) and value.get('ownership_marker_sha256') == sha(INSTALL_MARKER)
            and value.get('files') == inventory(folder / 'payload')
            and value.get('payload_receipt_sha256') == sha(folder / 'payload/application' / RECEIPT), 'Recipe/payload/receipt changed; use its exact source.')
    require(valid_ci(value.get('full_ci', {}), source), 'Exact-source Full CI proof is missing.')
    verify(folder / 'payload/application', source)
    return value


def verify_installed(folder, installed, source):
    require(os.name == 'nt', 'Installed byte/decoder verification requires actual Windows execution.')
    installed = native.no_links(installed)
    require(not native.overlap(installed, folder), 'Select the actual installed application, not this build payload.')
    import winreg
    with winreg.OpenKey(winreg.HKEY_CURRENT_USER, r'Software\AeroScience\Beta\v0.8.1') as key:
        registered, kind = winreg.QueryValueEx(key, 'InstallDirectory')
    require(kind == winreg.REG_SZ and os.path.normcase(str(native.no_links(registered))) == os.path.normcase(str(installed)), 'The beta081 installation is not registered at this exact folder.')
    marker_path = native.no_links(installed / 'BETA081-INSTALL.ini')
    require(marker_path.stat().st_size <= 65536, 'Installed ownership marker is oversized.')
    marker = marker_path.read_bytes()
    config = configparser.ConfigParser()
    try:
        config.read_string(marker.decode('utf-16' if marker.startswith((b'\xff\xfe', b'\xfe\xff')) else 'utf-8-sig'))
    except (configparser.Error, UnicodeError):
        raise ValueError('Installed ownership marker is malformed.') from None
    require(config.get('AeroScienceBeta081', 'Product', fallback='') == 'A081B101-37B0-4F61-9B2E-E89E876D516B'
            and config.get('AeroScienceBeta081', 'Version', fallback='') == VERSION, 'Installed beta081 ownership marker differs.')
    from installer_release import pe
    pe(native.no_links(installed / 'unins000.exe'))
    value = verify_installer(folder, source)
    require(sha(marker_path) == value.get('ownership_marker_sha256'), 'Installed ownership marker bytes differ from this installer receipt.')
    expected = {n.removeprefix('application/'): s for n, s in value['files'].items() if n.startswith('application/')}
    require(inventory(installed / 'application') == expected, 'Installed application bytes differ; do not inherit an earlier build pass.')
    for name in GUIDES:
        require(sha(native.no_links(installed / name)) == value['files'][name], 'Installed tester documentation differs.')
    native_integrity(installed / 'application', execute=True)
    return value


def acceptance(source, setup_sha, receipt_sha):
    return dict(schema=SCHEMA_PREFIX + '-acceptance-1', version=VERSION, source_commit=source, installer_sha256=setup_sha,
                installer_receipt_sha256=receipt_sha, publication_approved=False,
                tests={k: dict(name=v, outcome='Not Tested', notes='') for k, v in REQUIRED.items()},
                deferred_beta_testing={k: dict(name=v, outcome='Deferred') for k, v in DEFERRED.items()}, critical_defects=[])


def readiness(folder, source, acceptance_path=None, ci=None):
    failures, installer = [], None
    try:
        installer = verify_installer(folder, source)
    except (ValueError, OSError, KeyError, TypeError) as error:
        failures.append(str(error))
    tests = acceptance(source, '', '')['tests']
    critical = []
    if acceptance_path and installer:
        observed = read(acceptance_path)
        require(all(observed.get(k) == v for k, v in dict(schema=SCHEMA_PREFIX + '-acceptance-1', version=VERSION, source_commit=source,
                installer_sha256=installer['installer_sha256'], installer_receipt_sha256=sha(folder / BUILD)).items()), 'Acceptance identifies different installer bytes.')
        require(set(observed['tests']) == set(REQUIRED), 'Every short pre-distribution check must remain present.')
        for item in observed['tests'].values():
            require(item.get('outcome') in ('Passed', 'Failed', 'Blocked', 'Not Tested'), 'Invalid observation outcome.')
            require(isinstance(item.get('notes'), str) and len(item['notes']) <= 4000, 'Observations need bounded text notes.')
            require(item['outcome'] != 'Passed' or item.get('personally_observed') is True and len(item['notes'].strip()) >= 12,
                    'Passes require personal observation on this installer and meaningful notes.')
        tests, critical = observed['tests'], observed.get('critical_defects', [])
        require(isinstance(critical, list) and all(isinstance(item, str) and 0 < len(item) <= 4000 for item in critical), 'Critical defects must remain a list of actual observations.')
    proof = read(ci) if ci else (installer or {}).get('full_ci', {})
    automation = {'name': 'Full CI on exact beta source', 'outcome': 'Passed' if valid_ci(proof, source) else 'Not Tested', 'run_url': proof.get('url')}
    return dict(schema=SCHEMA_PREFIX + '-readiness-1', version=VERSION, channel='beta', source_commit=source,
                installer_sha256=installer['installer_sha256'] if installer else None,
                distribution_ready=bool(installer) and not critical and automation['outcome'] == 'Passed' and all(v['outcome'] == 'Passed' for v in tests.values()),
                required_pre_beta={'packaging': dict(outcome='Blocked' if failures else 'Passed', problems=failures), 'automation': automation, **tests},
                deferred_beta_testing=acceptance(source, '', '')['deferred_beta_testing'], critical_defects=critical,
                publication_approved=False, stable_release_approved=False)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('action', choices=['metadata', 'source-check', 'preflight', 'publication-paths', 'stage-toolbar', 'verify-toolbar', 'seal', 'verify', 'record-installer', 'verify-installer', 'verify-installed', 'readiness', 'capture-ci'])
    for name in ('folder', 'output', 'sdk', 'approval', 'report', 'compiler', 'vc', 'tool-report', 'installed', 'acceptance', 'ci', 'intermediate'):
        parser.add_argument('--' + name, type=Path)
    parser.add_argument('--source')
    parser.add_argument('--run-id')
    parser.add_argument('--confirmed', action='store_true')
    args = parser.parse_args()
    try:
        if args.action == 'metadata': value = identity()
        elif args.action == 'source-check': source_check(args.source); value = dict(source_commit=args.source)
        elif args.action == 'publication-paths': publication_paths(args.folder, args.intermediate); value = dict(valid=True)
        elif args.action == 'preflight':
            value = preflight(args.source, args.sdk, args.approval, args.output, args.confirmed)
            if args.report: write(args.report, value)
            print(json.dumps(value, indent=2)); return 0 if value['ready'] else 1
        elif args.action == 'stage-toolbar': stage_toolbar(args.folder, args.source); value = dict(stage=str(args.folder))
        elif args.action == 'verify-toolbar': value = dict(files_verified=len(community(args.folder, args.source)), installed_acceptance='Not Tested', publication_approved=False)
        elif args.action == 'seal': value = dict(receipt_sha256=seal(args.folder, args.source))
        elif args.action == 'verify': value = verify(args.folder, args.source)
        elif args.action == 'capture-ci': value = capture_ci(args.run_id, args.source)
        elif args.action == 'record-installer': value = record_installer(args.folder, args.source, args.compiler, args.vc, args.tool_report, args.ci)
        elif args.action == 'verify-installer': value = verify_installer(args.folder, args.source)
        elif args.action == 'verify-installed': value = verify_installed(args.folder, args.installed, args.source)
        else: value = readiness(args.folder, args.source, args.acceptance, args.ci)
        if args.report: write(args.report, value)
        print(json.dumps(value, indent=2))
    except (ValueError, OSError, KeyError, TypeError, subprocess.SubprocessError) as error:
        parser.exit(1, 'Beta 081 refused: ' + str(error) + '\n')
    return 0


if __name__ == '__main__':
    sys.exit(main())
