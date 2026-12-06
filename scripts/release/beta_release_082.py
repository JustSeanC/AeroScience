"""Source-bound local engineering policy for Beta 082."""
import argparse
import json
import os
from pathlib import Path, PurePosixPath, PureWindowsPath
import re
import sys
import uuid

import beta_release_081 as previous

ROOT, native = previous.ROOT, previous.native
require, read, sha, inventory, write = previous.require, previous.read, previous.sha, previous.inventory, previous.write
VERSION = '0.8.2-beta.1'
PACKAGE = previous.PACKAGE
PANEL = previous.PANEL
TITLE = 'AeroScience Beta'
BASELINE = '8e38a372591fbb3f9f59bf3a690fa9c32d69d672'


def source_check(source):
    def git(*args):
        return native.command(['git', '-C', ROOT, *args])

    require(re.fullmatch('[0-9a-f]{40}', source) and git('rev-parse', 'HEAD') == source, 'Exact source SHA required.')
    require(git('branch', '--show-current') in ('dev/0.8.2', ''), 'Use dev/0.8.2 or an explicitly pinned detached checkout.')
    require(not git('status', '--porcelain', '--untracked-files=all'), 'A clean source tree is required.')
    git('merge-base', '--is-ancestor', BASELINE, source)


def preflight(source, sdk, approval, output, confirmed):
    source_check(source)
    requested = output
    require(requested.is_absolute() and requested.name.startswith('Beta082-'), 'Choose a fresh absolute Beta082-* output.')
    output = native.no_links(requested)
    require(not output.exists() and output.parent.is_dir(), 'Choose a fresh output under an existing dedicated build parent.')
    sibling = output.with_name('Beta081-P08Preflight-' + uuid.uuid4().hex)
    previous.safe_output(sibling, sdk=sdk)
    local = Path(os.environ['LOCALAPPDATA'])
    require(not any(native.overlap(output, local / f'AeroScience-{name}-v0.8.2') for name in ('Beta', 'Development')),
            'Output overlaps a Beta 082 or local development profile.')
    require(not any(native.overlap(output, path) for path in previous.protected_roots()), 'Output overlaps protected storage.')
    require(not any(p.name.startswith('Beta082-') for p in output.parents), 'Do not nest inside an existing Beta082 attempt.')
    output_probe = output.with_name('Validation080-Beta082Preflight-' + uuid.uuid4().hex)
    proof = native.preflight(ROOT, source, sdk, approval, output_probe, confirmed)
    for row in proof['checks']:
        if row['name'] == 'source':
            row.update(outcome='Passed', evidence=source)
        elif row['name'] == 'output-isolation' and row['outcome'] == 'Passed':
            row['evidence'] = str(output)
        elif row['name'] == 'dotnet':
            pinned = read(ROOT / 'global.json')['sdk']
            selected = native.command(['dotnet', '--version'], cwd=ROOT)
            version = tuple(map(int, selected.split('.')))
            minimum = tuple(map(int, pinned['version'].split('.')))
            if pinned.get('rollForward') == 'latestPatch' and version >= minimum and version[:2] == minimum[:2] and version[2] // 100 == minimum[2] // 100:
                row.update(outcome='Passed', evidence=selected)
        if row['outcome'] == 'Passed':
            row.pop('next_action', None)
    proof.update(version=VERSION, profile='beta082', ready=all(r['outcome'] == 'Passed' for r in proof['checks']))
    return proof


def stage_toolbar(stage, source):
    previous.stage_toolbar(stage, source)
    replacements = [(previous.TITLE, TITLE), ('0.8.1-beta.1', VERSION),
                    ('Version="0.8.1"', 'Version="0.8.2"'), ('beta081', 'beta082'),
                    ('"minimumCompanionVersion": "0.8.1"', '"minimumCompanionVersion": "0.8.2"')]
    for path in stage.rglob('*'):
        if path.is_file() and path.suffix in ('.js', '.html', '.css', '.xml', '.json') and path.name not in (
                'AeroScience.Geography.js', 'geography-provenance.json', 'AeroScience.LocaleData.js'):
            text = path.read_text(encoding='utf-8')
            for old, new in replacements:
                text = text.replace(old, new)
            path.write_text(text, encoding='utf-8', newline='\n')


def verify_toolbar(folder, source):
    files = inventory(folder)
    index = {n.casefold(): n for n in files}
    manifest = read(folder / index['manifest.json'])
    require(manifest['title'] == TITLE and manifest['package_version'] == '0.8.2', 'SDK manifest identity differs.')
    declared = set()
    for row in read(folder / index['layout.json'])['content']:
        name = row['path'].replace('\\', '/')
        relative = PurePosixPath(name)
        key = name.casefold()
        require(not relative.is_absolute() and relative.as_posix() == name and '..' not in relative.parts
                and not PureWindowsPath(name).drive and key not in declared and key != 'layout.json',
                'Unsafe or repeated layout entry.')
        require(row['size'] == (folder / index[key]).stat().st_size, 'SDK layout size differs.')
        declared.add(key)
    require(index.keys() - {'layout.json', 'manifest.json'} <= declared, 'SDK output contains unindexed payload.')
    binary = (folder / index['ingamepanels/aeroscience_beta_v081_panel.spb']).read_bytes()
    require(len(binary) > 32 and not binary.lstrip().startswith((b'<', b'{')), 'SDK-compiled SPB required.')
    panel = f'html_ui/ingamepanels/{PANEL.casefold()}/'
    descriptor = read(folder / index[panel + 'toolbar-compatibility.json'])
    require(all(descriptor.get(k) == v for k, v in dict(profile='beta082', applicationVersion=VERSION,
            channel='beta', sourceCommit=source, protocol=1, minimumCompanionVersion='0.8.2').items()), 'Wrong toolbar descriptor.')
    script = (folder / index[panel + 'aeroscience.js']).read_text(encoding='utf-8-sig')
    require(all(text in script for text in ('AeroScience.Beta.0_8_1.Command.v1', 'AeroScience.Beta.0_8_1.Reply.v1',
            source, VERSION)), 'Toolbar sources or command identities differ.')
    return files


def seal(payload, source, sdk_proof):
    source_check(source)
    payload_files = inventory(payload)
    application = payload / 'application'
    previous.windows_payload(application)
    previous.runtime_disclosure(application)
    files = verify_toolbar(application / 'Toolbar' / PACKAGE, source)
    require(sdk_proof['files'] == files, 'Toolbar changed after SDK verification.')
    previous.previous.validate_native_javascript(sdk_proof['native_javascript'], files)
    for name in ('LICENSE', 'THIRD-PARTY-NOTICES.md'):
        require(sha(application / name) == sha(ROOT / name), 'Canonical license differs.')
    require(inventory(application / 'licenses') == inventory(ROOT / 'licenses'), 'Bundled license inventory differs.')
    identity = read(application / 'compiled-profile.json')
    require(identity['profile'] == 'beta082' and identity['source_commit'] == source and identity['version'] == VERSION
            and identity['desktop_sha256'] == sha(application / 'AeroScience.exe'), 'Compiled build proof differs.')
    require(identity['port'] == 5092 and identity['command_event'] == 'AeroScience.Beta.0_8_1.Command.v1'
            and identity['reply_event'] == 'AeroScience.Beta.0_8_1.Reply.v1'
            and identity['cookie'] == 'AeroScience.Beta.0_8_1.Session'
            and identity['configuration_directory'].endswith('/AeroScience-Beta-v0.8.1'), 'Beta profile identity differs.')
    startup = read(application / 'startup-no-simconnect.json')
    require(startup.get('source_commit') == source and startup.get('engine_sha256') == identity['engine_sha256'],
            'Published startup evidence differs from the payload.')
    if startup.get('status') == 'Blocked':
        require(startup.get('reason') == 'Existing beta profile preserved', 'Unknown published startup blocker.')
    else:
        require(all(startup.get(k) == v for k, v in dict(profile='beta082', source_commit=source,
                engine_sha256=identity['engine_sha256'], simconnect_present=False, selected='xplane12', api_denial='passed',
                offline_routes='passed', one_provider='passed', commbus_disabled='passed', custom_storage='passed',
                clean_shutdown='passed').items()), 'The published runtime did not pass the disposable X-Plane startup smoke.')
    for name, digest in identity['assemblies'].items():
        require(sha(application / (name + '.dll')) == digest, 'Inspected assembly changed: ' + name)
    assemblies = read(application / 'AeroScience.deps.json')['libraries']
    require(all(any(entry.startswith(adapter + '/') for entry in assemblies)
                for adapter in ('AeroScience.XPlane', 'AeroScience.SimConnect')), 'Both simulator adapters must be published.')
    original = ROOT / 'src/AeroScience.Engine/wwwroot/i18n'
    locales = application / 'wwwroot/i18n'
    for name, relative in [('manifest', 'locale-manifest.json'), ('schema', 'message-schema.json')] + [
            (locale, f'locales/{locale}.json') for locale in native.LOCALES]:
        require(sha(locales / relative) == sha(original / relative) == identity['presentation_resources'][name],
                'Loose and embedded locale hashes differ: ' + name)
    require(sha(locales / 'catalog.generated.js') == sha(original / 'catalog.generated.js'), 'Dashboard catalog differs.')
    stamp, policy = read(application / 'LidarRuntime/build.json'), native.lidar_source()
    decoder = application / 'LidarRuntime/AeroScience.LidarReader.exe'
    require(stamp['source'] == policy['source'] == identity['lidar_source'] and stamp['upstreamCommit'] == policy['upstreamCommit']
            and stamp['sha256'] == sha(decoder) == identity['lidar_sha256'], 'Pinned LiDAR identity differs.')
    reference = read(ROOT / 'tests/AeroScience.Tests/LidarOriginals/independent-reference.json')
    decode = read(application / 'lidar-check.json')
    require(decode['platform'] == 'Windows' and decode['points'] == 34923
            and decode['raw_protocol_sha256'] == reference['nativeProtocolSha256'], 'Genuine retained LiDAR fixture differs.')
    dependencies = read(application / 'native-dependencies.json')
    allowed = {'kernel32.dll', 'user32.dll', 'advapi32.dll', 'ntdll.dll', 'ucrtbase.dll', 'vcruntime140.dll',
               'vcruntime140_1.dll', 'msvcp140.dll', 'ws2_32.dll', 'bcrypt.dll', 'ole32.dll', 'oleaut32.dll',
               'shell32.dll', 'secur32.dll', 'shlwapi.dll', 'version.dll', 'winmm.dll', 'imm32.dll', 'combase.dll', 'gdi32.dll'}
    for name in ('SimConnect.dll', 'LidarRuntime/AeroScience.LidarReader.exe'):
        path = application / name
        actual = previous.imports(path)
        require(sha(path) == dependencies[name]['sha256'] and actual == sorted(dependencies[name]['imports'])
                and all(n in allowed or n.startswith(('api-ms-win-', 'ext-ms-win-')) for n in actual),
                'Native dependency differs or is unreviewed: ' + name)
    write(payload / 'BETA-PAYLOAD.json', dict(version=VERSION, source_commit=source, files=payload_files))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('action', choices=['preflight', 'stage', 'toolbar', 'seal', 'verify'])
    parser.add_argument('--source', required=True)
    parser.add_argument('--folder', type=Path, required=True)
    parser.add_argument('--report', type=Path)
    parser.add_argument('--sdk', type=Path)
    parser.add_argument('--approval', type=Path)
    parser.add_argument('--confirmed', action='store_true')
    args = parser.parse_args()
    source_check(args.source)
    if args.action == 'preflight':
        proof = preflight(args.source, args.sdk, args.approval, args.folder, args.confirmed)
        write(args.report, proof)
        require(proof['ready'], 'Engineering preflight is blocked; see ' + str(args.report))
    elif args.action == 'stage':
        stage_toolbar(args.folder, args.source)
    elif args.action == 'toolbar':
        print(json.dumps(verify_toolbar(args.folder, args.source)))
    elif args.action == 'seal':
        seal(args.folder, args.source, read(args.report))
    else:
        marker = args.folder / 'BETA-PAYLOAD.json'
        receipt = read(marker)
        require(receipt['source_commit'] == args.source and receipt['version'] == VERSION and
                receipt['files'] == inventory(args.folder, exclude=(marker.name,)), 'Sealed payload bytes differ.')


if __name__ == '__main__':
    try:
        main()
    except (ValueError, OSError, KeyError) as error:
        sys.exit(str(error))
