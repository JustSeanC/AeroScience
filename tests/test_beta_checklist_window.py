"""Checklist event-scope regression fixtures; no installed/simulator acceptance."""
import os
from pathlib import Path
import shutil
import subprocess
import unittest

ROOT = Path(__file__).resolve().parents[1]
FORM = ROOT / 'scripts/release/Open-080BetaAcceptance.ps1'

PORTABLE = r'''
$ErrorActionPreference='Stop'
Add-Type -TypeDefinition @'
namespace AeroScience.ChecklistFixture {
    public static class MessageBox {
        public static string Answer = "No";
        public static int Calls;
        public static string Show(string text, string title, string buttons, string icon) {
            Calls++; return Answer;
        }
    }
}
'@
$tokens=$null;$errors=$null
$ast=[Management.Automation.Language.Parser]::ParseFile($env:BETA_CHECKLIST_SCRIPT,[ref]$tokens,[ref]$errors)
if($errors){throw ($errors|Out-String)}
$definitions=($ast.FindAll({param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst]},$true)|ForEach-Object {$_.Extent.Text}) -join "`n"
# On Windows, PowerShell resolves the real WinForms type ahead of a duplicate
# namespace. Substitute only the dialog type in this portable fixture, leaving
# the callback, pending editor, busy guard and decisions under test unchanged.
if(-not $definitions.Contains('[Windows.Forms.MessageBox]')){throw 'Actual close confirmation type is missing.'}
$definitions=$definitions.Replace('[Windows.Forms.MessageBox]','[AeroScience.ChecklistFixture.MessageBox]')
$registration=$ast.Find({param($n) $n -is [Management.Automation.Language.InvokeMemberExpressionAst] -and $n.Member.Value -eq 'Add_FormClosing'},$true)
if($null -eq $registration){throw 'The real close callback registration is missing.'}
function New-ScopedFixture {
    . ([ScriptBlock]::Create($definitions))
    $row=[pscustomobject]@{Tag='identity';Cells=@([pscustomobject]@{Value='Identity'},[pscustomobject]@{Value='Passed'},[pscustomobject]@{Value='Earlier saved observation.'})}
    $grid=[pscustomobject]@{Rows=@($row);EndEditCalls=0;PendingEdit=$false}
    $grid|Add-Member ScriptMethod EndEdit {
        $this.EndEditCalls++
        if($this.PendingEdit){$this.Rows[0].Cells[2].Value='New note still in the current cell editor.'}
        return $true
    }
    $view=[pscustomobject]@{Busy=$false;Grid=$grid;Initial=@{identity=[pscustomobject]@{outcome='Passed';notes='Earlier saved observation.'}}}
    # Evaluate the application's actual callback argument inside its creator's
    # local scope, then invoke it after all named helper functions are gone.
    $handler=. ([ScriptBlock]::Create($registration.Arguments[0].Extent.Text))
    return [pscustomobject]@{View=$view;Handler=$handler}
}
$fixture=New-ScopedFixture
if(Get-Command Get-080ChecklistRequestForClose -ErrorAction SilentlyContinue){throw 'Fixture accidentally made the helper global.'}
$event=[pscustomobject]@{Cancel=$false}
switch($env:BETA_CLOSE_CASE){
    'clean' {$expectedCancel=$false;$expectedDialogs=0;$expectedEdits=1}
    'keep-notes' {$fixture.View.Grid.PendingEdit=$true;$expectedCancel=$true;$expectedDialogs=1;$expectedEdits=1}
    'discard-notes' {$fixture.View.Grid.PendingEdit=$true;[AeroScience.ChecklistFixture.MessageBox]::Answer='Yes';$expectedCancel=$false;$expectedDialogs=1;$expectedEdits=1}
    'busy' {$fixture.View.Busy=$true;$fixture.View.Grid.PendingEdit=$true;$expectedCancel=$true;$expectedDialogs=0;$expectedEdits=0}
    default {throw 'Unknown regression case.'}
}
& $fixture.Handler $null $event
if($event.Cancel -ne $expectedCancel){throw 'Close/save decision changed.'}
if([AeroScience.ChecklistFixture.MessageBox]::Calls -ne $expectedDialogs){throw 'Unsaved-change confirmation changed.'}
if($fixture.View.Grid.EndEditCalls -ne $expectedEdits){throw 'Pending editor/save operation handling changed.'}
if($fixture.View.Initial.identity.notes -cne 'Earlier saved observation.'){throw 'Close changed the saved-state snapshot.'}
Write-Output "Event scope and unsaved-note policy passed: $env:BETA_CLOSE_CASE. Synthetic fixture only."
'''

WINDOWS = r'''
$ErrorActionPreference='Stop'
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
[Windows.Forms.Application]::SetUnhandledExceptionMode([Windows.Forms.UnhandledExceptionMode]::CatchException)
$tokens=$null;$parseErrors=$null
$ast=[Management.Automation.Language.Parser]::ParseFile($env:BETA_CHECKLIST_SCRIPT,[ref]$tokens,[ref]$parseErrors)
if($parseErrors){throw ($parseErrors|Out-String)}
$definitions=($ast.FindAll({param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst]},$true)|ForEach-Object {$_.Extent.Text}) -join "`n"
function New-ScopedWindow {
    . ([ScriptBlock]::Create($definitions))
    $state=[pscustomobject]@{source_commit=('a'*40);instance=('1'*32);rows=@([pscustomobject]@{
        id='identity';title='Synthetic close smoke';instructions='Control lifecycle fixture only.';outcome='Not Tested';notes='';revision=$null})}
    return New-080ChecklistForm $state
}
$caught=[Collections.Generic.List[Exception]]::new()
$onException=[Threading.ThreadExceptionEventHandler]({param($sender,$event) $caught.Add($event.Exception)}.GetNewClosure())
[Windows.Forms.Application]::add_ThreadException($onException)
$view=$null
try {
    $view=New-ScopedWindow
    if(Get-Command Get-080ChecklistRequestForClose -ErrorAction SilentlyContinue){throw 'Fixture helper leaked into the event scope.'}
    $view.Form.Show();[Windows.Forms.Application]::DoEvents()
    $view.Close.PerformClick();[Windows.Forms.Application]::DoEvents()
    if($caught.Count){throw ($caught|ForEach-Object Message|Out-String)}
    if(-not $view.Form.IsDisposed){throw 'The actual Close checklist button did not close the form.'}
    Write-Output 'Actual Windows Close button passed after creator scope exited. Synthetic controls; no installed/simulator acceptance.'
} finally {
    if($null -ne $view){$view.Form.Dispose()}
    [Windows.Forms.Application]::remove_ThreadException($onException)
}
'''


class BetaChecklistWindowTests(unittest.TestCase):
    def run_powershell(self, script, case='', windows=False):
        pwsh = shutil.which('pwsh')
        self.assertIsNotNone(pwsh, 'PowerShell is required for the actual closure regression.')
        command = [pwsh, '-NoProfile'] + (['-STA'] if windows else []) + ['-Command', script]
        result = subprocess.run(command, env={**os.environ, 'BETA_CHECKLIST_SCRIPT': str(FORM), 'BETA_CLOSE_CASE': case},
                                capture_output=True, text=True, encoding='utf-8', timeout=45)
        self.assertEqual(0, result.returncode, result.stdout + result.stderr)

    def test_saved_rows_close_after_the_creator_scope_has_exited(self):
        self.run_powershell(PORTABLE, 'clean')

    def test_declining_discard_keeps_the_current_editor_and_window(self):
        self.run_powershell(PORTABLE, 'keep-notes')

    def test_explicit_discard_closes_without_changing_saved_notes(self):
        self.run_powershell(PORTABLE, 'discard-notes')

    def test_close_during_save_is_cancelled_without_editing_or_prompting(self):
        self.run_powershell(PORTABLE, 'busy')

    @unittest.skipUnless(os.name == 'nt', 'Actual WinForms close smoke requires Windows; portable scope tests run everywhere.')
    def test_actual_windows_close_button_after_creator_scope_exits(self):
        self.run_powershell(WINDOWS, windows=True)


if __name__ == '__main__':
    unittest.main()
