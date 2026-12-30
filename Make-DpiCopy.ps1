# Kazaguru DPI Fix | Copyright (c) 2026 PinTabs project | See LICENSE
# Windows PowerShell 5.1. This tool never launches the selected program.
[CmdletBinding()]
param([string]$Source = $env:KAZA_SOURCE)
$ErrorActionPreference = 'Stop'
if (!$Source) {
    Add-Type -AssemblyName System.Windows.Forms
    $picker = New-Object System.Windows.Forms.OpenFileDialog
    $picker.Title = '原版の Kazaguru.exe を選択（1.66・64 ビット版）'
    $picker.Filter = 'Kazaguru.exe|Kazaguru.exe'
    $picker.RestoreDirectory = $true
    $picker.DereferenceLinks = $false
    try {
        if ($picker.ShowDialog() -ne 'OK') {
            Write-Host 'キャンセルしました。出力はありません。'
            return
        }
        if ([IO.Path]::GetFileName($picker.FileName) -ne 'Kazaguru.exe') { throw 'Kazaguru.exe を選択してください。' }
        $Source = [IO.Path]::GetDirectoryName($picker.FileName)
    } finally { $picker.Dispose() }
}
$root = Get-Item -LiteralPath $Source -Force
if ($root -isnot [IO.DirectoryInfo] -or !$root.Parent -or
    $root.FullName.StartsWith('\\') -or
    [IO.DriveInfo]::new($root.Root.FullName).DriveType -eq 'Network') {
    throw 'ローカルの原版フォルダーを指定してください。'
}
function Assert-PlainItem($item) {
    if ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) {
        throw "リンクや同期用の特殊フォルダーは対象外です: $($item.Name)"
    }
}
for ($parent = $root; $parent; $parent = $parent.Parent) { Assert-PlainItem $parent }
$dest = Join-Path $root.Parent.FullName ($root.Name + '-DPI')
if (Test-Path -LiteralPath $dest) { throw "出力先が既に存在します。上書きしません: $dest" }
$required = [ordered]@{
    'Kazaguru.exe' = 'AE342DFEE914080248A592EFABFE65DA2F7420D0C9EB3750E1862EEDB892B2E7'
    'wow64\Kazawow64.exe' = '2881C364A6B0224FD8A780B44AFF676EAA3D8A06E36904E63945DCE4A02AD305'
    'Kazahook.dll' = 'D397ED03F2CDC507A7670E31F6D3C284AD7DFAC4FA501912E890DD9F68E8CFC6'
    'Kazasub.dll' = 'F9C956D048AE78F712BF52483750139A5C5AB68031928B56BAEA5DADDD297FC3'
    'wow64\Kazawow64.dll' = '9FD7779F8F7591D75C6D761500C3E59842E0AC0A4E54C08BA55D94C86E82EC0D'
}

Assert-PlainItem (Get-Item -LiteralPath (Join-Path $root.FullName 'wow64') -Force)
$files = @($required.Keys)
foreach ($rel in @('ReadMe.txt','Kazaguru.chm','Kazaguru.ini')) {
    if (Test-Path -LiteralPath (Join-Path $root.FullName $rel) -PathType Leaf) { $files += $rel }
}
foreach ($rel in $files) {
    $file = Get-Item -LiteralPath (Join-Path $root.FullName $rel) -Force
    Assert-PlainItem $file
    if ($required.Contains($rel) -and (Get-FileHash -LiteralPath $file.FullName -Algorithm SHA256).Hash -ne $required[$rel]) {
        throw "対象と異なるファイルです: $rel （1.66 の対応ビルド限定）"
    }
}
Add-Type -ReferencedAssemblies System.Xml.dll,System.dll -TypeDefinition @'
using System;
using System.ComponentModel;
using System.Runtime.InteropServices;
using System.Text;
using System.Xml;
public static class LocalManifest {
 delegate bool Visitor(IntPtr module,IntPtr type,IntPtr name,ushort lang,IntPtr data);
 [DllImport("kernel32",CharSet=CharSet.Unicode,SetLastError=true)]static extern IntPtr LoadLibraryEx(string path,IntPtr file,uint flags);
 [DllImport("kernel32")]static extern bool FreeLibrary(IntPtr h);
 [DllImport("kernel32",CharSet=CharSet.Unicode,SetLastError=true)]static extern bool EnumResourceLanguages(IntPtr h,IntPtr type,IntPtr name,Visitor fn,IntPtr data);
 [DllImport("kernel32",CharSet=CharSet.Unicode,SetLastError=true)]static extern IntPtr FindResourceEx(IntPtr h,IntPtr type,IntPtr name,ushort lang);
 [DllImport("kernel32")]static extern IntPtr LoadResource(IntPtr h,IntPtr res);
 [DllImport("kernel32")]static extern IntPtr LockResource(IntPtr res);
 [DllImport("kernel32")]static extern uint SizeofResource(IntPtr h,IntPtr res);
 [DllImport("kernel32",CharSet=CharSet.Unicode,SetLastError=true)]static extern IntPtr BeginUpdateResource(string file,bool delete);
 [DllImport("kernel32",CharSet=CharSet.Unicode,SetLastError=true)]static extern bool UpdateResource(IntPtr h,IntPtr type,IntPtr name,ushort lang,byte[] data,uint len);
 [DllImport("kernel32",CharSet=CharSet.Unicode,SetLastError=true)]static extern bool EndUpdateResource(IntPtr h,bool discard);
 static IntPtr type=(IntPtr)24,id=(IntPtr)1;
 static byte[] Read(string file,out ushort language){
  IntPtr h=LoadLibraryEx(file,IntPtr.Zero,2);
  if(h==IntPtr.Zero)throw new Win32Exception();
  try{
   int n=0;ushort found=0;
   if(!EnumResourceLanguages(h,type,id,(a,b,c,l,d)=>{found=l;n++;return true;},IntPtr.Zero)||n!=1)throw new Exception("Expected one manifest");
   language=found;
   var r=FindResourceEx(h,type,id,language);int len=(int)SizeofResource(h,r);
   if(len<=0||len>1048576)throw new Exception("Manifest size");
   byte[] bts=new byte[len];IntPtr ptr=LockResource(LoadResource(h,r));if(ptr==IntPtr.Zero)throw new Win32Exception();
   Marshal.Copy(ptr,bts,0,len);return bts;
  }finally{FreeLibrary(h);}
 }
 public static string Change(string file){
  ushort lang;var enc=new UTF8Encoding(false,true);
  string old=enc.GetString(Read(file,out lang));
  string orig="<dpiAware>true</dpiAware>", updated="<dpiAware>true/pm</dpiAware>";
  if(old.IndexOf(orig)<0||old.IndexOf(orig)!=old.LastIndexOf(orig)||old.Contains("<dpiAwareness"))throw new Exception("Unexpected declaration");
  string xml=old.Replace(orig,updated);
  var doc=new XmlDocument();doc.XmlResolver=null;doc.LoadXml(xml.TrimStart('\uFEFF').TrimEnd('\0'));
  byte[] bytes=enc.GetBytes(xml);
  var h=BeginUpdateResource(file,false);if(h==IntPtr.Zero)throw new Win32Exception();
  if(!UpdateResource(h,type,id,lang,bytes,(uint)bytes.Length)){var error=new Win32Exception();EndUpdateResource(h,true);throw error;}
  if(!EndUpdateResource(h,false))throw new Win32Exception();
  ushort check;if(enc.GetString(Read(file,out check))!=xml||check!=lang)throw new Exception("Verification failed");
  return file+" RT_MANIFEST 1 lang="+lang+" true -> true/pm";
 }
}
'@


# Work on private copies only. Rename after both manifests pass read-back.
$stage = Join-Path $root.Parent.FullName ('Kaza-incomplete-' + [Guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $stage | Out-Null
try {
    [void][IO.Directory]::CreateDirectory((Join-Path $stage 'wow64'))
    foreach ($rel in $files) {
        $from = Join-Path $root.FullName $rel
        $copy = Join-Path $stage $rel
        [IO.File]::Copy($from,$copy,$false)
        if ($required.Contains($rel) -and (Get-FileHash -LiteralPath $copy).Hash -ne $required[$rel]) {
            throw "コピー後の照合に失敗しました: $rel"
        }
    }
    foreach ($rel in 'Kazaguru.exe','wow64\Kazawow64.exe') {
        $copy = Join-Path $stage $rel
        if ((Get-AuthenticodeSignature -LiteralPath $copy).Status -ne 'NotSigned') { throw "署名の状態が対象外です: $rel" }
        [IO.File]::SetAttributes($copy, [IO.FileAttributes]::Normal)
        [void][LocalManifest]::Change($copy)
        Write-Host "$rel  true -> true/pm  SHA-256 $((Get-FileHash -LiteralPath $copy).Hash)"
    }
    [IO.Directory]::Move($stage,$dest)
    Write-Host "作成完了: $dest"
    Write-Host '自動起動設定は変更していません。原版と同時に起動しないでください。'
} catch {
    Write-Warning "未完成の作業用コピーは起動しないでください: $stage"
    throw
}