$ErrorActionPreference = "Stop"
Add-Type -AssemblyName System.Windows.Forms, System.Drawing
Add-Type -TypeDefinition @'
using System; using System.Runtime.InteropServices; using System.Threading;
public static class Lab {
  [StructLayout(LayoutKind.Sequential)] public struct DEVINFO { public int cb; public Guid cls; public uint inst; public IntPtr r; }
  [DllImport("setupapi.dll", SetLastError = true)] static extern IntPtr SetupDiCreateDeviceInfoList(ref Guid cls, IntPtr h);
  [DllImport("setupapi.dll", SetLastError = true, CharSet = CharSet.Unicode)] static extern bool SetupDiCreateDeviceInfoW(IntPtr set, string name, ref Guid cls, string text, IntPtr h, uint flags, ref DEVINFO info);
  [DllImport("setupapi.dll", SetLastError = true, CharSet = CharSet.Unicode)] static extern bool SetupDiSetDeviceRegistryPropertyW(IntPtr set, ref DEVINFO info, uint prop, byte[] data, int size);
  [DllImport("setupapi.dll", SetLastError = true)] static extern bool SetupDiCallClassInstaller(uint what, IntPtr set, ref DEVINFO info);
  [DllImport("newdev.dll", SetLastError = true, CharSet = CharSet.Unicode)] static extern bool UpdateDriverForPlugAndPlayDevicesW(IntPtr h, string id, string inf, uint flags, out bool reboot);
  static void Ok(bool done, string what) { if (!done) throw new Exception(what + " failed: 0x" + Marshal.GetLastWin32Error().ToString("X")); }
  public static void Add(string id, string inf) {
    var cls = new Guid("4d36e968-e325-11ce-bfc1-08002be10318"); var set = SetupDiCreateDeviceInfoList(ref cls, IntPtr.Zero);
    var info = new DEVINFO(); info.cb = Marshal.SizeOf(info);
    Ok(SetupDiCreateDeviceInfoW(set, "Display", ref cls, null, IntPtr.Zero, 1, ref info), "create");
    var ids = System.Text.Encoding.Unicode.GetBytes(id + "\0\0"); Ok(SetupDiSetDeviceRegistryPropertyW(set, ref info, 1, ids, ids.Length), "hardware id");
    Ok(SetupDiCallClassInstaller(0x19, set, ref info), "register"); bool reboot; Ok(UpdateDriverForPlugAndPlayDevicesW(IntPtr.Zero, id, inf, 1, out reboot), "install"); Console.WriteLine("second display: installed, reboot asked: " + reboot);
  }
  [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)] public struct MODE { [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)] public string dn; public short sv, dv, size, extra; public int fields, x, y, orient, fixedOut; public short color, duplex, yres, tt, collate; [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)] public string form; public short log; public int bpp, w, h, flags, hz, i1, i2, i3, i4, i5, i6, i7, i8; }
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int ChangeDisplaySettingsExW(string device, ref MODE mode, IntPtr h, uint flags, IntPtr p);
  public static int Size(string device, int w, int h) { var m = new MODE(); m.size = (short)Marshal.SizeOf(m); m.w = w; m.h = h; m.fields = 0x180000; return ChangeDisplaySettingsExW(device, ref m, IntPtr.Zero, 0, IntPtr.Zero); }
  [DllImport("user32.dll")] static extern IntPtr GetForegroundWindow();
  [DllImport("user32.dll")] static extern IntPtr GetAncestor(IntPtr h, uint kind);
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetClassNameW(IntPtr h, System.Text.StringBuilder t, int n);
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetWindowTextW(IntPtr h, System.Text.StringBuilder t, int n);
  [DllImport("user32.dll")] static extern bool GetWindowRect(IntPtr h, out System.Drawing.Rectangle r);
  [DllImport("user32.dll")] static extern bool IsZoomed(IntPtr h);
  [DllImport("user32.dll")] static extern bool IsIconic(IntPtr h);
  public static string Front() {
    var front = GetForegroundWindow(); var owner = GetAncestor(front, 3); var name = new System.Text.StringBuilder(99); GetClassNameW(front, name, 99);
    var title = new System.Text.StringBuilder(99); GetWindowTextW(owner, title, 99); System.Drawing.Rectangle r; GetWindowRect(owner, out r);
    return "in front: " + name + (front == owner ? "" : " of its window") + " [" + title + "] at " + r.X + "," + r.Y + " to " + r.Width + "," + r.Height + (IsZoomed(owner) ? " maximized" : "") + (IsIconic(owner) ? " minimized" : "") + " on display " + (r.X + r.Width > 2048 ? 2 : 1);
  }
  [DllImport("user32.dll")] static extern void keybd_event(byte vk, byte scan, uint flags, UIntPtr extra);
  public static void Chord(params int[] keys) { foreach (var k in keys) { keybd_event((byte)k, 0, (uint)(k >= 0x25 && k <= 0x28 || k == 0x5B ? 1 : 0), UIntPtr.Zero); Thread.Sleep(40); } for (int i = keys.Length - 1; i >= 0; i--) { var k = keys[i]; keybd_event((byte)k, 0, (uint)(k >= 0x25 && k <= 0x28 || k == 0x5B ? 3 : 2), UIntPtr.Zero); Thread.Sleep(40); } }
}
'@ -ReferencedAssemblies System.Drawing.Primitives, System.Runtime.InteropServices, System.Threading.Thread, System.Console, System.Runtime
function Screens([string]$when) { Write-Host "second display: screens ${when}: $(([System.Windows.Forms.Screen]::AllScreens | ForEach-Object { "$($_.DeviceName) $($_.Bounds) primary=$($_.Primary)" }) -join ' ; ')" }
Screens "before"
$folder = New-Item -ItemType Directory (Join-Path $env:RUNNER_TEMP "second-display")
$zip = Join-Path $folder "driver.zip"
Invoke-WebRequest "https://github.com/VirtualDrivers/Virtual-Display-Driver/releases/download/26.12.3/VirtualDisplayDriver-x64.Driver.Only.zip" -OutFile $zip
$sum = (Get-FileHash $zip).Hash.ToLower()
if ($sum -ne "9238068c6288e05445381e7bfb111d71e1a554d44f5f9293d5156d181c83c066") { throw "another file came: $sum" }
Expand-Archive $zip (Join-Path $folder "driver")
Get-ChildItem $folder -Recurse -File | ForEach-Object { Write-Host "second display: file $($_.FullName.Substring($folder.FullName.Length)) $($_.Length)" }
$inf = (Get-ChildItem $folder -Recurse -Filter *.inf | Select-Object -First 1).FullName
$cat = (Get-ChildItem $folder -Recurse -Filter *.cat | Select-Object -First 1).FullName
$signed = Get-AuthenticodeSignature $cat
Write-Host "second display: signed $($signed.Status) by $($signed.SignerCertificate.Subject)"
$store = New-Object System.Security.Cryptography.X509Certificates.X509Store "TrustedPublisher", "LocalMachine"
$store.Open("ReadWrite"); $store.Add($signed.SignerCertificate); $store.Close()
Get-Content $inf | Select-String "Root\\|SettingsPath|xml" | ForEach-Object { Write-Host "second display: inf $_" }
$xml = Get-ChildItem $folder -Recurse -Filter *.xml | Select-Object -First 1
if ($xml) { New-Item -ItemType Directory -Force C:\VirtualDisplayDriver | Out-Null; $settings = [xml](Get-Content $xml.FullName -Raw); $sizes = @($settings.SelectNodes("//resolution")); $sizes | Select-Object -Skip 1 | ForEach-Object { [void]$_.ParentNode.RemoveChild($_) }; $sizes[0].width = "1024"; $sizes[0].height = "768"; Write-Host "second display: size $($sizes[0].OuterXml)"; $settings.Save("C:\VirtualDisplayDriver\vdd_settings.xml") }
[Lab]::Add("Root\MttVDD", $inf)
foreach ($n in 1..20) { Start-Sleep 1; if ([System.Windows.Forms.SystemInformation]::MonitorCount -gt 1) { break } }
Screens "after ${n}s"
if ([System.Windows.Forms.SystemInformation]::MonitorCount -lt 2) { DisplaySwitch.exe /extend; Start-Sleep 5; Screens "after extend" }

$other = [System.Windows.Forms.Screen]::AllScreens | Where-Object { -not $_.Primary }
Start-Sleep 2
Screens "at the start"

New-Item -Force HKCU:\Software\Microsoft\Clipboard | Out-Null; Set-ItemProperty HKCU:\Software\Microsoft\Clipboard EnableClipboardHistory 1
New-Item -Force HKLM:\SOFTWARE\Policies\Microsoft\Windows\System | Out-Null; Set-ItemProperty HKLM:\SOFTWARE\Policies\Microsoft\Windows\System AllowClipboardHistory 1 -Type DWord
Get-Service cbdhsvc* | ForEach-Object { try { Set-Service $_.Name -StartupType Manual -ErrorAction SilentlyContinue; Start-Service $_.Name -ErrorAction Stop } catch { Write-Host "second display: $_" }; Write-Host "second display: clipboard service $($_.Name) $((Get-Service $_.Name).Status)" }
