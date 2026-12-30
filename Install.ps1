#requires -Version 5.1
[CmdletBinding()]
param(
    [ValidateSet('Both','Air','Thermal')][string]$Mode,
    [string]$GameDir,
    [string]$SetupPath,
    [switch]$VerifyOnly,
    [switch]$NoActivate
)
$ErrorActionPreference = 'Stop'
$root = $PSScriptRoot
$utf = [Text.UTF8Encoding]::new($false)
$setupHash = '383354D97BAB8378BCC132E2E214010F7220F45021903108754BC4DAC01B8ECA'
$dllHash = '8F696784A60B5CB6F9AA8E7C6C68F3481D27075D80C8BC8994AC9649F1E9025A'
$standard = 'https://reshade.me/downloads/ReShade_Setup_6.9.1.exe'
$profileRoot = Join-Path $env:APPDATA 'Carrier Command 2'
$modRoot = Join-Path $profileRoot 'mods'
$config = Join-Path $profileRoot 'mods.xml'
$plan = [Collections.Generic.List[object]]::new()
$folders = [Collections.Generic.List[string]]::new()
$written = [Collections.Generic.List[string]]::new()
$enabled = [Collections.Generic.List[string]]::new()
$destinations = @{}
$token = [Guid]::NewGuid().ToString('N')

function Get-CC2Hash([byte[]]$Data) {
    $sha = [Security.Cryptography.SHA256]::Create()
    try { return [BitConverter]::ToString($sha.ComputeHash($Data)).Replace('-','') }
    finally { $sha.Dispose() }
}
function Get-CC2File([string]$Base,[string]$Rel) {
    if ($Rel -notmatch '^[A-Za-z0-9._/-]+$' -or $Rel -match '(^|/)\.{0,2}(/|$)') { throw "Некорректный путь в комплекте — $Rel" }
    return [IO.Path]::Combine($Base,$Rel.Replace('/','\'))
}
function Test-CC2Game([string]$Dir) {
    return ($Dir -and [IO.File]::Exists("$Dir\carrier_command.exe") -and [IO.Directory]::Exists("$Dir\rom_0"))
}
function Find-CC2Game {
    $steam = (Get-ItemProperty 'HKCU:\Software\Valve\Steam' -ErrorAction SilentlyContinue).SteamPath
    $libs = @($steam, (Join-Path ([Environment]::GetFolderPath('ProgramFilesX86')) 'Steam'))
    foreach ($loc in @($libs)) {
        if (!$loc) { continue }
        $vdf = "$loc\steamapps\libraryfolders.vdf"
        if ([IO.File]::Exists($vdf)) {
            foreach ($line in [IO.File]::ReadAllLines($vdf)) {
                if ($line -match '"path"\s+"([^"]+)"') { $libs += $Matches[1].Replace('\\','\') }
            }
        }
    }
    foreach ($loc in $libs) {
        if (!$loc) { continue }
        $dir = "$loc\steamapps\common\Carrier Command 2"
        if (Test-CC2Game $dir) { return $dir }
    }
    return ''
}
function Assert-CC2Closed {
    if (Get-Process -Name carrier_command,carrier_command_vr,dedicated_server -ErrorAction SilentlyContinue | Where-Object {
        $_.ProcessName -ne 'dedicated_server' -or $_.Path -eq "$GameDir\dedicated_server.exe"
    }) { throw 'Сначала закройте Carrier Command 2 и её локальный сервер.' }
}
function Get-CC2PatchedAsset($Part) {
    $file = Get-CC2File "$GameDir\rom_0" $Part.path
    $data = [IO.File]::ReadAllBytes($file)
    if ((Get-CC2Hash $data) -ne $Part.inputSHA256) {
        throw "Другая версия ресурса $file. Нужна чистая совместимая установка CC2 v1.5.20."
    }
    $buf = [IO.MemoryStream]::new()
    try {
        $at = 0
        foreach ($edit in $Part.edits) {
            $offset = [int]$edit[0]
            $skip = [int]$edit[1]
            if ($offset -lt $at -or $skip -lt 0 -or ($offset + $skip) -gt $data.Length) { throw "Ошибка границ правки $file" }
            $buf.Write($data,$at,($offset-$at))
            if ($Part.encoding -eq 'base64') { $insert = [Convert]::FromBase64String($edit[2]) }
            else { $insert = $utf.GetBytes([string]$edit[2]) }
            $buf.Write($insert,0,$insert.Length)
            $at = $offset + $skip
        }
        $buf.Write($data,$at,($data.Length-$at))
        $result = $buf.ToArray()
    } finally { $buf.Dispose() }
    if ((Get-CC2Hash $result) -ne $Part.outputSHA256) { throw "Ошибка проверки результата $file" }
    return ,$result
}
function Get-CC2ReShade {
    Add-Type -AssemblyName System.IO.Compression
    if (!$SetupPath -and [IO.File]::Exists("$root\ReShade_Setup_6.9.1.exe")) { $SetupPath = "$root\ReShade_Setup_6.9.1.exe" }
    if ($SetupPath) { $package = [IO.File]::ReadAllBytes((Resolve-Path -LiteralPath $SetupPath).Path) }
    else {
        Write-Host "Загружаю стандартный ReShade 6.9.1 с $standard"
        $oldProtocols = [Net.ServicePointManager]::SecurityProtocol
        $client = [Net.WebClient]::new()
        try {
            [Net.ServicePointManager]::SecurityProtocol = $oldProtocols -bor [Net.SecurityProtocolType]::Tls12
            $package = $client.DownloadData($standard)
        } finally { $client.Dispose(); [Net.ServicePointManager]::SecurityProtocol = $oldProtocols }
    }
    if ((Get-CC2Hash $package) -ne $setupHash) { throw 'Контрольная сумма дистрибутива ReShade не совпала.' }
    # The verified 6.9.1 setup contains a ZIP at this specific offset. Never execute it.
    $stream = [IO.MemoryStream]::new($package,155648,4007390,$false)
    try {
        $archive = [IO.Compression.ZipArchive]::new($stream,[IO.Compression.ZipArchiveMode]::Read)
        try {
            $entry = $archive.GetEntry('ReShade32.dll')
            if (!$entry) { throw 'В дистрибутиве нет ReShade32.dll.' }
            $src = $entry.Open()
            $dst = [IO.MemoryStream]::new()
            try { $src.CopyTo($dst); $engine = $dst.ToArray() }
            finally { $dst.Dispose(); $src.Dispose() }
        } finally { $archive.Dispose() }
    } finally { $stream.Dispose() }
    if ((Get-CC2Hash $engine) -ne $dllHash) { throw 'Контрольная сумма ReShade32.dll не совпала.' }
    return ,$engine
}
function Add-CC2File([string]$File,[byte[]]$Data,[string]$Hash) {
    if ($destinations.ContainsKey($File)) { throw "Повторный путь $File" }
    $destinations[$File]=$true
    if ($null -ne $Data -and (Get-CC2Hash $Data) -ne $Hash) { throw "Ошибка проверки комплекта — $File" }
    if ([IO.File]::Exists($File) -and (Get-CC2Hash ([IO.File]::ReadAllBytes($File))) -eq $Hash) { return }
    if (Test-Path -LiteralPath $File) { throw "Обнаружена другая версия. Не перезаписываю $File. См. README.md." }
    $plan.Add([pscustomobject]@{File=$File; Data=$Data; Hash=$Hash})
}
function Get-CC2Config {
    $doc = [Xml.XmlDocument]::new()
    $doc.XmlResolver=$null
    if ([IO.File]::Exists($config)) {
        $script:priorBytes = [IO.File]::ReadAllBytes($config)
        $stream = [IO.MemoryStream]::new($script:priorBytes)
        try { $doc.Load($stream) } finally { $stream.Dispose() }
        if ($doc.DocumentElement.Name -ne 'data' -or $doc.DocumentType) { throw 'Неизвестный формат mods.xml.' }
    } else { $doc.LoadXml('<data/>') }
    $node = $doc.SelectSingleNode('/data/active_mod_folders')
    if (!$node) { $node=$doc.DocumentElement.AppendChild($doc.CreateElement('active_mod_folders')) }
    $changed = $false
    $paths = @($node.SelectNodes('path'))
    foreach ($name in $enabled) {
        $native = $env:APPDATA.TrimEnd('\','/') + '/Carrier Command 2/mods/' + $name
        $same = @($paths | Where-Object { $_.GetAttribute('value').Replace('/','\').TrimEnd('\') -eq "$modRoot\$name" })
        if ($same.Count -eq 1 -and $same[0].GetAttribute('value') -ceq $native) { continue }
        foreach ($old in $same) { [void]$node.RemoveChild($old) }
        $add=$doc.CreateElement('path')
        $add.SetAttribute('value',$native)
        [void]$node.AppendChild($add)
        $changed = $true
    }
    foreach ($item in $paths) {
        $other = $item.GetAttribute('value').Replace('/','\').TrimEnd('\')
        if (!$other -or ![IO.Path]::IsPathRooted($other) -or $other.StartsWith('\\')) { continue }
        foreach ($name in $enabled) {
            $prefix = "$modRoot\$name\content\"
            if ($other -eq "$modRoot\$name") { continue }
            foreach ($file in $destinations.Keys) {
                if ($file.StartsWith($prefix,[StringComparison]::OrdinalIgnoreCase) -and [IO.File]::Exists("$other\content\"+$file.Substring($prefix.Length))) {
                    throw "Пересечение с активным модом $other — $file. Выберите моды вручную или устраните конфликт."
                }
            }
        }
    }
    if (!$changed -or $NoActivate) { return }
    $settings = [Xml.XmlWriterSettings]::new()
    $settings.Encoding = $utf
    $settings.Indent = $true
    $ms = [IO.MemoryStream]::new()
    $writer = [Xml.XmlWriter]::Create($ms,$settings)
    try { $doc.Save($writer); $writer.Flush(); return ,$ms.ToArray() }
    finally { $writer.Dispose(); $ms.Dispose() }
}
function New-CC2Folder([string]$Folder) {
    if ([IO.Directory]::Exists($Folder)) { return }
    New-CC2Folder ([IO.Path]::GetDirectoryName($Folder))
    [void][IO.Directory]::CreateDirectory($Folder)
    $folders.Add($Folder)
}
function Write-CC2File($Item) {
    $file=$Item.File
    New-CC2Folder ([IO.Path]::GetDirectoryName($file))
    $tmp="$file.$token.tmp"
    $stream=[IO.File]::Open($tmp,'CreateNew','Write','None')
    try {
        try { $stream.Write($Item.Data,0,$Item.Data.Length) } finally { $stream.Dispose() }
        if ((Get-CC2Hash ([IO.File]::ReadAllBytes($tmp))) -ne $Item.Hash) { throw "Ошибка записи $file" }
        [IO.File]::Move($tmp,$file)
        $written.Add($file)
    } finally { if ([IO.File]::Exists($tmp)) { [IO.File]::Delete($tmp) } }
}

if (!$Mode) {
    Write-Host 'Carrier Command 2 | 1 — оба мода   2 — только авиация   3 — только тепловизор'
    Write-Host 'Для тепловизора добавляется стандартный ReShade с reshade.me в каталог игры.'
    $choice=Read-Host 'Введите 1, 2 или 3. Для отмены нажмите Enter'
    switch ($choice) { '1' { $Mode='Both' } '2' { $Mode='Air' } '3' { $Mode='Thermal' } default { return } }
}
if ($Mode -ne 'Air') { $enabled.Add('WhiteHot') }
if ($Mode -ne 'Thermal') { $enabled.Add('NavalAirWing') }
if (!$GameDir) { $GameDir=Find-CC2Game }
if (!$GameDir -and !$VerifyOnly) { $GameDir=(Read-Host 'Папка с carrier_command.exe').Trim(' ','"') }
if (!(Test-CC2Game $GameDir)) { throw 'Игра не найдена. Укажите -GameDir с путём к папке Carrier Command 2.' }
$GameDir=(Resolve-Path -LiteralPath $GameDir).Path
Write-Host "Carrier Command 2 — $GameDir"
Write-Host "Выбрано — $($enabled -join ', ')"
if (!$VerifyOnly) { Assert-CC2Closed }
$catalog=([IO.File]::ReadAllText("$root\manifest.json") | ConvertFrom-Json)
foreach ($name in $enabled) {
    $base="$modRoot\$name"
    $files=$catalog.$name
    $parts=([IO.File]::ReadAllText("$root\patches\$name.json") | ConvertFrom-Json)
    $expected=if ($name -eq 'NavalAirWing') { 127 } else { 6 }
    if (($files.Count + $parts.Count) -ne $expected) { throw "Неполный комплект $name" }
    foreach ($item in $files) {
        if ($item.target -notin @('mod.xml','thumbnail.png') -and $item.target -notmatch '^content/meshes/.+\.mesh$') { throw 'Неизвестный тип файла.' }
        $bytes=[IO.File]::ReadAllBytes((Get-CC2File $root $item.source))
        Add-CC2File (Get-CC2File $base $item.target) $bytes $item.sha256
    }
    foreach ($part in $parts) {
        if ($part.path -notmatch '^(game_objects|locale|textures|shaders)/.+\.(xml|csv|txtr|glsl)$') { throw 'Неизвестный тип ресурса.' }
        $bytes=Get-CC2PatchedAsset $part
        Add-CC2File (Get-CC2File "$base\content" $part.path) $bytes $part.outputSHA256
    }
    if ([IO.Directory]::Exists($base)) {
        foreach ($f in [IO.Directory]::EnumerateFiles($base,'*',[IO.SearchOption]::AllDirectories)) {
            if (!$destinations.ContainsKey($f)) { throw "В каталоге мода есть посторонний файл — $f. См. README.md." }
        }
    }
    Write-Host "$name — проверено файлов: $expected"
}
if ($enabled.Contains('WhiteHot')) {
    $br=[IO.BinaryReader]::new([IO.File]::OpenRead("$GameDir\carrier_command.exe"))
    try {
        $br.BaseStream.Position=60
        $br.BaseStream.Position=$br.ReadUInt32()+4
        if ($br.ReadUInt16() -ne 0x14c) { throw 'Нужна 32-разрядная версия игры, без VR.' }
    } finally { $br.Dispose() }
    if ($catalog.ReShade.Count -ne 3) { throw 'Неполная конфигурация ReShade.' }
    $runtime=@('opengl32.dll','ReShade.ini','WhiteHotFX')
    $found=@($runtime | Where-Object { Test-Path -LiteralPath "$GameDir\$_" })
    if ($found.Count -gt 0 -and $found.Count -lt 3) { throw 'Обнаружена другая или неполная установка ReShade. См. README.md.' }
    foreach ($item in $catalog.ReShade) {
        if ($item.target -notin @('ReShade.ini','WhiteHotFX/WhiteHot.ini','WhiteHotFX/WhiteHot.fx')) { throw 'Неизвестный файл ReShade.' }
        $bytes=[IO.File]::ReadAllBytes((Get-CC2File $root $item.source))
        Add-CC2File (Get-CC2File $GameDir $item.target) $bytes $item.sha256
    }
    Add-CC2File "$GameDir\opengl32.dll" $null $dllHash
}
$priorBytes=$null
$newConfig=Get-CC2Config
$engineEntry=$plan | Where-Object { $_.File -eq "$GameDir\opengl32.dll" }
if ($engineEntry) {
    if (!$VerifyOnly -or $SetupPath) { $engineEntry.Data=Get-CC2ReShade }
    else { Write-Host 'Проверка без сети. При установке будет загружен стандартный ReShade 6.9.1.' }
}
Write-Host "Новых файлов — $($plan.Count). Изменение mods.xml — $($null -ne $newConfig)."
if ($VerifyOnly) { Write-Host 'Проверка завершена. Запись отключена.'; return }
Assert-CC2Closed
try {
    foreach ($item in $plan) { Write-CC2File $item }
    if ($newConfig) {
        Assert-CC2Closed
        New-CC2Folder $profileRoot
        $tmp="$config.$token.tmp"
        try {
            [IO.File]::WriteAllBytes($tmp,$newConfig)
            if ($priorBytes) {
                if ((Get-CC2Hash ([IO.File]::ReadAllBytes($config))) -ne (Get-CC2Hash $priorBytes)) { throw 'Список модов изменился во время установки.' }
                $backup="$profileRoot\mods.before-cc2-$token.xml.bak"
                [IO.File]::Replace($tmp,$config,$backup)
                Write-Host "Копия старого списка модов — $backup"
            } else { [IO.File]::Move($tmp,$config) }
        } finally { if ([IO.File]::Exists($tmp)) { [IO.File]::Delete($tmp) } }
    }
} catch {
    $problem=$_
    for ($i=$written.Count-1; $i -ge 0; $i--) {
        try { [IO.File]::Delete($written[$i]) } catch { Write-Warning $_ }
    }
    for ($i=$folders.Count-1; $i -ge 0; $i--) {
        try { [IO.Directory]::Delete($folders[$i],$false) } catch { Write-Warning $_ }
    }
    throw $problem
}
Write-Host 'Готово. Запустите игру и проверьте переключатели в разделе Игра → Моды.'
if ($NoActivate) { Write-Host 'Включите выбранные моды вручную и перезапустите игру.' }
if ($enabled.Contains('WhiteHot')) { Write-Host 'Короткое нажатие Alt переключает режим WHOT.' }
