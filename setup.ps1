# ==================================================================
#  INSTALADOR AUTOMATICO - Programas (Google Drive)
#  Uso (PowerShell como Administrador):
#      irm https://SEU_LINK/setup.ps1 | iex
# ==================================================================

[System.Net.ServicePointManager]::SecurityProtocol = [System.Net.SecurityProtocolType]::Tls12
$ErrorActionPreference = 'Stop'
$ProgressPreference    = 'SilentlyContinue'   # acelera o download

# ------------------------------------------------------------------
# 1. CONFIGURACAO - PREENCHA AQUI
# ------------------------------------------------------------------
# Id    : ID do arquivo no Google Drive (veja as instrucoes no fim deste arquivo)
# Args  : argumentos de instalacao silenciosa (variam por instalador!)
# Sha256: opcional, mas recomendado (Get-FileHash arquivo.exe -Algorithm SHA256)
$Programas = @(
    @{ Nome = 'Google Chrome'; Id = '1jHJCGzHzvVie-SuS0LYck6_hjnETYJNX'; Arquivo = 'ChromeSetup.exe'; Args = 'Get-FileHash ChromeSetup.exe -Algorithm SHA256';  Sha256 = '' },
    #@{ Nome = 'Programa 2'; Id = 'COLE_O_ID_AQUI'; Arquivo = 'programa2.msi'; Args = '';    Sha256 = '' }
    # @{ Nome = 'Programa 3'; Id = '...'; Arquivo = 'programa3.exe'; Args = '/VERYSILENT /NORESTART'; Sha256 = '' }
)

# Programas com fonte oficial: instalados pelo winget (opcional)
$Winget = @(
    # 'Notepad++.Notepad++',
    # '7zip.7zip'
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
        $args = "/i `"$Caminho`" /qn /norestart $($Programa.Args)"
        $p = Start-Process msiexec.exe -ArgumentList $args -Wait -PassThru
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
    return
}

New-Item -ItemType Directory -Force -Path $TempDir, $LogDir | Out-Null
Start-Transcript -Path (Join-Path $LogDir ("instalacao_{0:yyyyMMdd_HHmmss}.log" -f (Get-Date))) | Out-Null

$sucesso = @(); $falhas = @()

try {
    # --------------------------------------------------------------
    # 4. PROGRAMAS DO GOOGLE DRIVE
    # --------------------------------------------------------------
    foreach ($prog in $Programas) {
        Write-Host "`n=> $($prog.Nome)" -ForegroundColor Yellow
        try {
            if ($prog.Id -like 'COLE_*') { throw 'ID do Drive nao preenchido.' }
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
        winget install --id $id --exact --silent --accept-package-agreements --accept-source-agreements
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
}

# ==================================================================
#  COMO PEGAR O ID DE UM ARQUIVO DO GOOGLE DRIVE
#  1. Abra a pasta, clique com o botao direito no arquivo > Compartilhar > Copiar link
#  2. O link tem o formato:  https://drive.google.com/file/d/ESTE_E_O_ID/view
#  3. Cole o trecho ESTE_E_O_ID no campo Id acima.
#  O arquivo precisa estar como "Qualquer pessoa com o link".
# ==================================================================
