# Existing P05 toolchain discovery, shared by the opt-in v0.8.1 build lanes.
function Initialize-081NativeTools([string]$Repository) {
    if((Get-Command cl.exe -ErrorAction SilentlyContinue) -and (Get-Command dumpbin.exe -ErrorAction SilentlyContinue) -and $env:VSCMD_ARG_TGT_ARCH -eq 'x64'){return}
    $toolchain=& python -c 'import sys,os,json,subprocess;from pathlib import Path;sys.path.insert(0,str(Path(sys.argv[1])/"scripts/build"));from lidar_runtime import msvc_environment;locator=Path(os.environ["ProgramFiles(x86)"])/"Microsoft Visual Studio/Installer/vswhere.exe";vs=subprocess.check_output([str(locator),"-latest","-products","*","-requires","Microsoft.VisualStudio.Component.VC.Tools.x86.x64","-property","installationPath"],text=True).strip();env=msvc_environment(Path(vs)/"Common7/Tools/VsDevCmd.bat");print(json.dumps({k:env[k] for k in ("PATH","INCLUDE","LIB","LIBPATH","VSCMD_ARG_TGT_ARCH") if k in env}))' $Repository
    if($LASTEXITCODE -ne 0){throw 'Installed Visual Studio x64 C++ tools could not be initialized. No toolchain or runtime is downloaded.'}
    $paths=$toolchain|ConvertFrom-Json
    foreach($entry in $paths.PSObject.Properties){[Environment]::SetEnvironmentVariable($entry.Name,[string]$entry.Value,'Process')}
}
