#requires -Version 7.2
[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
$taskName = 'VI-BR-PORT - Atualizacoes dos forks'
$binary = (Get-Process -Id $PID).Path
$script = Join-Path $PSScriptRoot 'Monitor.ps1'
$arguments = '-NoLogo -NoProfile -NonInteractive -WindowStyle Hidden -ExecutionPolicy RemoteSigned -File "' + $script + '" -Agendada'
$action = New-ScheduledTaskAction -Execute $binary -Argument $arguments -WorkingDirectory $PSScriptRoot
$schedule = New-ScheduledTaskTrigger -Once -At ((Get-Date).AddMinutes(30)) -RepetitionInterval (New-TimeSpan -Minutes 30)
$settings = New-ScheduledTaskSettingsSet -StartWhenAvailable -MultipleInstances IgnoreNew -ExecutionTimeLimit (New-TimeSpan -Minutes 25) -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries
$identity = [Security.Principal.WindowsIdentity]::GetCurrent().Name
$principal = New-ScheduledTaskPrincipal -UserId $identity -LogonType Interactive -RunLevel Limited
$definition = @{
    TaskName = $taskName
    Action = $action
    Trigger = $schedule
    Settings = $settings
    Principal = $principal
    Description = 'Consulta refs públicas do GitHub e guarda a trilha de mudanças para o VI-BR-PORT.'
    Force = $true
}
Register-ScheduledTask @definition
