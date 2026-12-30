#requires -Version 5.1
[CmdletBinding()]
param(
    [ValidateSet('Both','Air','Thermal','Vehicles','Ground')][string]$Mode,
    [string]$GameDir,
    [string]$SetupPath,
    [switch]$VerifyOnly,
    [switch]$KeepRevolutionSlots,
    [switch]$BindAlt,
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
$updates = [Collections.Generic.List[object]]::new()
$profileFiles = @{}
$revolution = $null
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
function Get-CC2Revolution {
    if (![IO.File]::Exists($config)) { return }
    $xml = [Xml.XmlDocument]::new()
    $xml.XmlResolver=$null
    $xml.Load($config)
    if ($xml.DocumentType) { throw 'Неизвестный формат mods.xml.' }
    $found = @()
    foreach ($entry in $xml.SelectNodes('/data/active_mod_folders/path')) {
        $path=$entry.GetAttribute('value').Replace('/','\').TrimEnd('\')
        if ($path -match '^[A-Za-z]:\\.+\\1489630\\3460002110$') {
            if (![IO.Directory]::Exists("$path\content")) { throw 'В списке активных модов есть Revolution, но его папка недоступна.' }
            $found += $path
        }
    }
    if ($found.Count -gt 1) { throw 'Найдены несколько активных копий Revolution.' }
    if ($found.Count -eq 1) { return $found[0] }
}
function Get-CC2PatchedAsset($Part,[string]$SourceRoot="$GameDir\rom_0") {
    $file = Get-CC2File $SourceRoot $Part.path
    $data = [IO.File]::ReadAllBytes($file)
    if ((Get-CC2Hash $data) -ne $Part.inputSHA256) {
        throw "Другая версия ресурса $file. Проверьте версию CC2 v1.5.20 и, если включён, Revolution 1.7-1."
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
function Add-CC2File([string]$File,[byte[]]$Data,[string]$Hash,[string[]]$Previous) {
    if ($destinations.ContainsKey($File)) { throw "Повторный путь $File" }
    $destinations[$File]=$true
    if ($null -ne $Data -and (Get-CC2Hash $Data) -ne $Hash) { throw "Ошибка проверки комплекта — $File" }
    $old=$null
    if ([IO.File]::Exists($File)) {
        $current=Get-CC2Hash ([IO.File]::ReadAllBytes($File))
        if ($current -eq $Hash) { return }
        if ($Previous -and $current -in $Previous -and (
            $File.StartsWith("$modRoot\NavalAirWing\",[StringComparison]::OrdinalIgnoreCase) -or
            $File.StartsWith("$modRoot\RevolutionWhiteHot\",[StringComparison]::OrdinalIgnoreCase)
        )) {
            $old=$current
        }
    }
    if (!$old -and (Test-Path -LiteralPath $File)) { throw "Обнаружена другая версия. Не перезаписываю $File. См. README.md." }
    $plan.Add([pscustomobject]@{File=$File; Data=$Data; Hash=$Hash; Old=$old})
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
    $revNode = $null
    if ($revolution) {
        $revNode = $paths | Where-Object { $_.GetAttribute('value').Replace('/','\').TrimEnd('\') -eq $revolution } | Select-Object -First 1
        if (!$revNode) { throw 'Список модов изменился во время проверки.' }
    }
    foreach ($name in $enabled) {
        $native = $env:APPDATA.TrimEnd('\','/') + '/Carrier Command 2/mods/' + $name
        $same = @($paths | Where-Object { $_.GetAttribute('value').Replace('/','\').TrimEnd('\') -eq "$modRoot\$name" })
        $priority = $revNode -and $name -in @('GroundForcesRU','NavalAirWing')
        if ($same.Count -eq 1 -and $same[0].GetAttribute('value') -ceq $native) {
            if (!$priority -or [array]::IndexOf($paths,$same[0]) -lt [array]::IndexOf($paths,$revNode)) { continue }
        }
        foreach ($old in $same) { [void]$node.RemoveChild($old) }
        $add=$doc.CreateElement('path')
        $add.SetAttribute('value',$native)
        if ($priority) { [void]$node.InsertBefore($add,$revNode) }
        else { [void]$node.AppendChild($add) }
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
                    if ($other -eq $revolution -and $profileFiles.ContainsKey($file)) { continue }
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
        if ($Item.Old) {
            if ((Get-CC2Hash ([IO.File]::ReadAllBytes($file))) -ne $Item.Old) { throw "Файл изменился во время установки — $file" }
            $saved = "$profileRoot\backup-cc2-$token\" + $file.Substring($modRoot.Length+1)
            New-CC2Folder ([IO.Path]::GetDirectoryName($saved))
            [IO.File]::Replace($tmp,$file,$saved)
            $updates.Add([pscustomobject]@{File=$file; Backup=$saved; Hash=$Item.Hash})
        } else {
            [IO.File]::Move($tmp,$file)
            $written.Add($file)
        }
    } finally { if ([IO.File]::Exists($tmp)) { [IO.File]::Delete($tmp) } }
}

$interactive = !$Mode
if ($interactive) {
    Write-Host 'Carrier Command 2  |  V7 beta 3'
    Write-Host '1 — весь комплект     2 — авиация     3 — тепловизор'
    Write-Host '4 — наземная техника   5 — авиация и наземная техника'
    Write-Host 'White Hot использует Lua при активном Revolution, в обычной игре добавляется ReShade с reshade.me.'
    $choice=Read-Host 'Выберите 1–5. Для отмены нажмите Enter'
    switch ($choice) { '1' { $Mode='Both' } '2' { $Mode='Air' } '3' { $Mode='Thermal' } '4' { $Mode='Ground' } '5' { $Mode='Vehicles' } default { return } }
}
if ($Mode -in 'Both','Thermal') { $enabled.Add('WhiteHot') }
if ($Mode -in 'Both','Vehicles','Air') { $enabled.Add('NavalAirWing') }
if ($Mode -in 'Both','Vehicles','Ground') { $enabled.Add('GroundForcesRU') }
if (!$GameDir) { $GameDir=Find-CC2Game }
if (!$GameDir -and !$VerifyOnly) { $GameDir=(Read-Host 'Папка с carrier_command.exe').Trim(' ','"') }
if (!(Test-CC2Game $GameDir)) { throw 'Игра не найдена. Укажите -GameDir с путём к папке Carrier Command 2.' }
$GameDir=(Resolve-Path -LiteralPath $GameDir).Path
$profileName='Standard'
$sourceRoot="$GameDir\rom_0"
$revolution=Get-CC2Revolution
if ($revolution) {
    $profileName='Revolution'
    if ($enabled.Contains('WhiteHot')) {
        $slot8="$GameDir\rom_0\scripts\library_custom_8.lua"
        if (![IO.File]::Exists($slot8) -or ([IO.FileInfo]$slot8).Length -ne 0) { throw 'Недоступен пустой слот Lua 8. См. README.md.' }
        [void]$enabled.Remove('WhiteHot')
        $enabled.Add('RevolutionWhiteHot')
    }
    $sourceRoot="$revolution\content"
    if ($enabled.Contains('NavalAirWing') -and !$KeepRevolutionSlots) {
        $slot="$GameDir\rom_0\scripts\library_custom_7.lua"
        if (![IO.File]::Exists($slot) -or ([IO.FileInfo]$slot).Length -ne 0) { throw 'Недоступен пустой слот Lua 7. См. README.md.' }
        $enabled.Add('Su33Pylons')
    }
}
$profileParts=[IO.File]::ReadAllText("$root\patches\$profileName.json") | ConvertFrom-Json
Write-Host "Carrier Command 2 — $GameDir ($profileName)"
Write-Host "Выбрано — $($enabled -join ', ')"
if (!$VerifyOnly) { Assert-CC2Closed }
$catalog=([IO.File]::ReadAllText("$root\manifest.json") | ConvertFrom-Json)
foreach ($name in $enabled) {
    $base="$modRoot\$name"
    $files=$catalog.$name
    $parts=([IO.File]::ReadAllText("$root\patches\$name.json") | ConvertFrom-Json)
    $expected=@{NavalAirWing=181;GroundForcesRU=68;WhiteHot=6;Su33Pylons=2;RevolutionWhiteHot=3}[$name]
    if ($revolution -and $name -eq 'GroundForcesRU') { $expected=67 }
    $adapt=@()
    if ($name -in 'NavalAirWing','GroundForcesRU') { $adapt=@($profileParts.$name) }
    if (($files.Count + $parts.Count + $adapt.Count) -ne $expected) { throw "Неполный комплект $name" }
    foreach ($item in $files) {
        if (!($name -eq 'RevolutionWhiteHot' -and $item.target -eq 'content/scripts/library_custom_8.lua') -and !($name -eq 'Su33Pylons' -and $item.target -eq 'content/scripts/library_custom_7.lua') -and $item.target -notin @('mod.xml','thumbnail.png') -and $item.target -notmatch '^content/meshes/.+\.mesh$') { throw 'Неизвестный тип файла.' }
        $bytes=[IO.File]::ReadAllBytes((Get-CC2File $root $item.source))
        Add-CC2File (Get-CC2File $base $item.target) $bytes $item.sha256 $item.previousSHA256
    }
    foreach ($part in $parts) {
        if ($part.path -notmatch '^(game_objects|locale|textures|shaders)/.+\.(xml|csv|txtr|glsl)$') { throw 'Неизвестный тип ресурса.' }
        $bytes=Get-CC2PatchedAsset $part
        Add-CC2File (Get-CC2File "$base\content" $part.path) $bytes $part.outputSHA256 $part.previousSHA256
    }
    foreach ($part in $adapt) {
        if ($part.path -notmatch '^game_objects/vehicle_chassis_(wing_heavy|wing_small|rotor_small|wheel_small|wheel_medium|wheel_mule)\.xml$') { throw 'Неизвестное шасси.' }
        $bytes=Get-CC2PatchedAsset $part $sourceRoot
        $target=Get-CC2File "$base\content" $part.path
        $profileFiles[$target]=$true
        Add-CC2File $target $bytes $part.outputSHA256 $part.previousSHA256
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
if ($enabled.Contains('RevolutionWhiteHot')) {
    $bindings=Join-Path $profileRoot 'keybindings.xml'
    # Keyboard settings are local. Never replace an existing bindings file.
    if (Test-Path -LiteralPath $bindings) {
        Write-Host 'Существующие настройки клавиатуры сохраняются. Для одного нажатия Alt назначьте его на карту техники в игре.'
    } else {
        $useAlt = $BindAlt.IsPresent
        if ($interactive -and !$useAlt -and !$VerifyOnly -and !$NoActivate) {
            Write-Host 'Карта техники по умолчанию открывается по Tab, тепловизор по двойному Tab.'
            Write-Host 'Можно назначить левый Alt вместо Tab. В прицеле один Alt переключит WHOT, двойной откроет карту.'
            $useAlt = (Read-Host 'Введите 1 для левого Alt или нажмите Enter, чтобы оставить Tab') -eq '1'
        }
        if ($useAlt) {
            $keys=$utf.GetBytes('<data version="1"><keyboard><input_43 key="342" pointer="3"/></keyboard></data>')
            Add-CC2File $bindings $keys (Get-CC2Hash $keys)
            Write-Host 'В план добавлена привязка карты техники к левому Alt.'
        }
    }
}
$priorBytes=$null
$newConfig=Get-CC2Config
$engineEntry=$plan | Where-Object { $_.File -eq "$GameDir\opengl32.dll" }
if ($engineEntry) {
    if (!$VerifyOnly -or $SetupPath) { $engineEntry.Data=Get-CC2ReShade }
    else { Write-Host 'Проверка без сети. При установке будет загружен стандартный ReShade 6.9.1.' }
}
Write-Host "Файлов к записи — $($plan.Count). Изменение mods.xml — $($null -ne $newConfig)."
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
    for ($i=$updates.Count-1; $i -ge 0; $i--) {
        $item=$updates[$i]
        try {
            if ((Get-CC2Hash ([IO.File]::ReadAllBytes($item.File))) -eq $item.Hash) {
                [IO.File]::Replace($item.Backup,$item.File,"$($item.Backup).failed")
            } else { Write-Warning "Файл изменили во время установки. Копия — $($item.Backup)" }
        } catch { Write-Warning "Ошибка восстановления. Копия — $($item.Backup)" }
    }
    for ($i=$written.Count-1; $i -ge 0; $i--) {
        try { [IO.File]::Delete($written[$i]) } catch { Write-Warning $_ }
    }
    for ($i=$folders.Count-1; $i -ge 0; $i--) {
        try { [IO.Directory]::Delete($folders[$i],$false) } catch { Write-Warning $_ }
    }
    throw $problem
}
if ($updates.Count) { Write-Host "Копии обновлённых файлов — $profileRoot\backup-cc2-$token" }
Write-Host 'Готово. Запустите игру и проверьте переключатели в разделе Игра → Моды.'
if ($NoActivate) { Write-Host 'Включите выбранные моды вручную и перезапустите игру.' }
if ($enabled.Contains('WhiteHot')) { Write-Host 'Короткое нажатие Alt переключает режим WHOT.' }

if ($enabled.Contains('RevolutionWhiteHot')) {
    Write-Host 'В камере с картой на Alt нажмите Alt один раз для WHOT, дважды для карты. Со стандартной картой на Tab нажмите Tab дважды для WHOT.'
}
