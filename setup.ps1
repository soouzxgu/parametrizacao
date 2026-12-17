# ==================================================================
#  INSTALADOR AUTOMATICO - Programas (Google Drive)
#  Uso (PowerShell como Administrador):
#      irm https://SEU_LINK/setup.ps1 | iex
# ==================================================================

[System.Net.ServicePointManager]::SecurityProtocol = [System.Net.SecurityProtocolType]::Tls12
# Guarda as configuracoes da sessao para restaura-las no final (o iex roda na sessao atual)
$PrefErroOriginal      = $ErrorActionPreference
$PrefProgressoOriginal = $ProgressPreference
$ErrorActionPreference = 'Stop'
$ProgressPreference    = 'SilentlyContinue'   # remove a barra de progresso: downloads bem mais rapidos

# ------------------------------------------------------------------
# 1. CONFIGURACAO - PREENCHA AQUI
# ------------------------------------------------------------------
# Id    : ID do arquivo no Google Drive (veja as instrucoes no fim deste arquivo)
# Args  : argumentos de instalacao silenciosa (variam por instalador!)
# Sha256: opcional, mas recomendado (Get-FileHash arquivo.exe -Algorithm SHA256)
$Programas = @(
    @{ Nome = 'TeamViewer Host';    Id = '1qnJ7nM7LaoYAVPr1r9dltFyx4QwM5deW'; Arquivo = 'TeamViewer_Host_Setup.exe'; Args = '/S'; Sha256 = '' },
    @{ Nome = 'CyberProtect Agent'; Id = '1tPf5FUT2Rc61GjT3RtC-ze_V8miDPtDo'; Arquivo = 'Hylink.CyberProtect_AgentForWindows_web.exe'; Args = ''; Sha256 = '' },
    @{ Nome = 'Dell SupportAssist'; Id = '1O9it9GtmwvllqUkfH66ZWNoohO-XKt8o'; Arquivo = 'SupportAssistLauncher.exe'; Args = ''; Sha256 = ''; SomenteDell = $true }
)

# Programas com fonte oficial: instalados pelo winget (opcional)
$Winget = @(
    'Google.Chrome',
    'Mozilla.Firefox',
    'RARLab.WinRAR',
    'Adobe.Acrobat.Reader.64-bit',
    'Oracle.JavaRuntimeEnvironment'   # Java 8 (versao mais recente da 8)
)

$TempDir = 'C:\TempInstaladores'
$LogDir  = 'C:\ProgramData\Instalador'

# ------------------------------------------------------------------
# 2. FUNCOES
# ------------------------------------------------------------------
function Get-DriveFile {
    param([string]$Id, [string]$Destino)

    $url = "https://drive.usercontent.google.com/download?id=$Id&export=download&confirm=t"
    Invoke-WebRequest -Uri $url -OutFile $Destino -UseBasicParsing

    # Se o Drive devolver uma pagina HTML (permissao negada, cota excedida), o arquivo comeca com '<'
    $fs  = [System.IO.File]::OpenRead($Destino)
    $buf = New-Object byte[] 16
    [void]$fs.Read($buf, 0, 16)
    $fs.Close()
    if ($buf[0] -eq 0x3C) {
        throw 'O Google Drive devolveu uma pagina em vez do arquivo (verifique o compartilhamento ou o limite de downloads).'
    }
}

function Install-Programa {
    param($Programa, [string]$Caminho)

    if ($Caminho -like '*.msi') {
        $msiArgs = "/i `"$Caminho`" /qn /norestart $($Programa.Args)"
        $p = Start-Process msiexec.exe -ArgumentList $msiArgs -Wait -PassThru
    }
    elseif ($Programa.Args) {
        $p = Start-Process $Caminho -ArgumentList $Programa.Args -Wait -PassThru
    }
    else {
        $p = Start-Process $Caminho -Wait -PassThru
    }

    # 0 = sucesso, 3010 = sucesso (reinicio pendente)
    if ($p.ExitCode -notin 0, 3010) { throw "Codigo de saida $($p.ExitCode)" }
    if ($p.ExitCode -eq 3010) { Write-Host '   [!] Reinicio necessario ao final.' -ForegroundColor Yellow }
}

# ------------------------------------------------------------------
# 3. VERIFICACOES INICIAIS
# ------------------------------------------------------------------
Clear-Host
Write-Host '==================================================' -ForegroundColor Cyan
Write-Host '            INSTALADOR AUTOMATICO                 ' -ForegroundColor Cyan
Write-Host '==================================================' -ForegroundColor Cyan

$admin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $admin) {
    Write-Host '[-] Execute o PowerShell como Administrador.' -ForegroundColor Red
    $ErrorActionPreference = $PrefErroOriginal
    $ProgressPreference    = $PrefProgressoOriginal
    return
}

New-Item -ItemType Directory -Force -Path $TempDir, $LogDir | Out-Null
Start-Transcript -Path (Join-Path $LogDir ("instalacao_{0:yyyyMMdd_HHmmss}.log" -f (Get-Date))) | Out-Null

# Programas marcados com SomenteDell so sao instalados em maquinas Dell
$ehDell = [bool]((Get-CimInstance Win32_ComputerSystem).Manufacturer -match 'Dell')

$sucesso = @(); $falhas = @()

try {
    # --------------------------------------------------------------
    # 4. PROGRAMAS DO GOOGLE DRIVE
    # --------------------------------------------------------------
    foreach ($prog in $Programas) {
        Write-Host "`n=> $($prog.Nome)" -ForegroundColor Yellow
        if ($prog.SomenteDell -and -not $ehDell) {
            Write-Host '   [i] Maquina nao e Dell. Ignorado.' -ForegroundColor Gray
            continue
        }
        try {
            if ($prog.Id -like 'COLE_*' -or $prog.Id -like 'ID_DO_*') { throw 'ID do Drive nao preenchido.' }
            $arq = Join-Path $TempDir $prog.Arquivo

            Write-Host '   Baixando...' -ForegroundColor Cyan
            Get-DriveFile -Id $prog.Id -Destino $arq

            if ($prog.Sha256) {
                $hash = (Get-FileHash $arq -Algorithm SHA256).Hash
                if ($hash -ne $prog.Sha256) { throw "Hash SHA256 nao confere ($hash)." }
            }

            Write-Host '   Instalando...' -ForegroundColor Cyan
            Install-Programa -Programa $prog -Caminho $arq
            Write-Host '   [+] OK' -ForegroundColor Green
            $sucesso += $prog.Nome
        }
        catch {
            Write-Host "   [-] Falha: $($_.Exception.Message)" -ForegroundColor Red
            $falhas += $prog.Nome
        }
    }

    # --------------------------------------------------------------
    # 5. PROGRAMAS VIA WINGET
    # --------------------------------------------------------------
    foreach ($id in $Winget) {
        Write-Host "`n=> winget: $id" -ForegroundColor Yellow
        if (-not (Get-Command winget -ErrorAction SilentlyContinue)) {
            Write-Host '   [-] winget nao encontrado.' -ForegroundColor Red; $falhas += $id; continue
        }
        winget install --id $id --exact --silent --disable-interactivity --accept-package-agreements --accept-source-agreements
        if ($LASTEXITCODE -eq 0) { $sucesso += $id } else { $falhas += $id }
    }
}
finally {
    # ----------------------------------------------------------------
    # 6. LIMPEZA E RESUMO
    # ----------------------------------------------------------------
    Remove-Item -Path $TempDir -Recurse -Force -ErrorAction SilentlyContinue

    Write-Host "`n==================================================" -ForegroundColor Cyan
    Write-Host "Instalados: $($sucesso.Count)  |  Falhas: $($falhas.Count)" -ForegroundColor Cyan
    if ($falhas.Count -gt 0) { Write-Host "Falharam: $($falhas -join ', ')" -ForegroundColor Red }
    Write-Host "Log em: $LogDir" -ForegroundColor Gray
    Write-Host '==================================================' -ForegroundColor Cyan
    Stop-Transcript | Out-Null

    # Restaura as configuracoes originais da sessao
    $ErrorActionPreference = $PrefErroOriginal
    $ProgressPreference    = $PrefProgressoOriginal
}

# ==================================================================
#  COMO PEGAR O ID DE UM ARQUIVO DO GOOGLE DRIVE
#  1. Abra a pasta, clique com o botao direito no arquivo > Compartilhar > Copiar link
#  2. O link tem o formato:  https://drive.google.com/file/d/ESTE_E_O_ID/view
#  3. Cole o trecho ESTE_E_O_ID no campo Id acima.
#  O arquivo precisa estar como "Qualquer pessoa com o link".
# ==================================================================
