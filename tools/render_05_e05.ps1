# Register task-local OFL fonts in this Windows session, render read-only, then unload.
$ErrorActionPreference='Stop'
$root=(Resolve-Path (Join-Path $PSScriptRoot '..')).Path
Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class E05Fonts {
 [DllImport("gdi32.dll", CharSet=CharSet.Unicode)] public static extern int AddFontResourceEx(string f,uint flags,IntPtr reserved);
 [DllImport("gdi32.dll", CharSet=CharSet.Unicode)] public static extern bool RemoveFontResourceEx(string f,uint flags,IntPtr reserved);
 [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern IntPtr SendMessageTimeout(IntPtr h,uint m,IntPtr w,IntPtr l,uint f,uint timeout,out IntPtr r);
}
'@
$fonts=Get-ChildItem (Join-Path $root 'tools/assets/lora') -Filter '*.ttf' | Where-Object Name -notlike '*Variable*'
try{
 foreach($font in $fonts){[void][E05Fonts]::AddFontResourceEx($font.FullName,0,[IntPtr]::Zero)}
 $result=[IntPtr]::Zero;[void][E05Fonts]::SendMessageTimeout([IntPtr]0xffff,0x001D,[IntPtr]::Zero,[IntPtr]::Zero,2,1000,[ref]$result)
 & (Join-Path $PSScriptRoot 'render_docx_word.ps1') -Only '05_Phan_tich_giao_tac_TV2.docx'
}finally{
 foreach($font in $fonts){[void][E05Fonts]::RemoveFontResourceEx($font.FullName,0,[IntPtr]::Zero)}
}
