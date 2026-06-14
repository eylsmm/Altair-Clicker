$ErrorActionPreference = 'SilentlyContinue'

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing

$script:uid1 = -join ((65..90) + (97..122) | Get-Random -Count 15 | % { [char]$_ })
$script:uid2 = -join ((65..90) + (97..122) | Get-Random -Count 14 | % { [char]$_ })
$tmpId = Get-Random -Minimum 1000 -Maximum 9999

$nativeCode = @"
using System;
using System.Runtime.InteropServices;

public class $($script:uid1) {
    [DllImport("user32.dll", CharSet = CharSet.Auto, CallingConvention = CallingConvention.StdCall)]
    private static extern uint SendInput(uint nInputs, INPUT[] pInputs, int cbSize);

    [StructLayout(LayoutKind.Sequential)]
    private struct INPUT { public uint type; public MOUSEINPUT mi; }

    [StructLayout(LayoutKind.Sequential)]
    private struct MOUSEINPUT {
        public int dx; public int dy;
        public uint mouseData; public uint dwFlags;
        public uint time; public IntPtr dwExtraInfo;
    }

    private const uint INPUT_MOUSE          = 0;
    private const uint MOUSEEVENTF_LEFTDOWN  = 0x0002;
    private const uint MOUSEEVENTF_LEFTUP    = 0x0004;
    private const uint MOUSEEVENTF_RIGHTDOWN = 0x0008;
    private const uint MOUSEEVENTF_RIGHTUP   = 0x0010;

    public static void ClickLeft() {
        INPUT[] inputs = new INPUT[2];
        inputs[0].type = INPUT_MOUSE; inputs[0].mi.dwFlags = MOUSEEVENTF_LEFTDOWN;
        inputs[1].type = INPUT_MOUSE; inputs[1].mi.dwFlags = MOUSEEVENTF_LEFTUP;
        SendInput(2, inputs, Marshal.SizeOf(typeof(INPUT)));
    }

    public static void ClickRight() {
        INPUT[] inputs = new INPUT[2];
        inputs[0].type = INPUT_MOUSE; inputs[0].mi.dwFlags = MOUSEEVENTF_RIGHTDOWN;
        inputs[1].type = INPUT_MOUSE; inputs[1].mi.dwFlags = MOUSEEVENTF_RIGHTUP;
        SendInput(2, inputs, Marshal.SizeOf(typeof(INPUT)));
    }
}

public class $($script:uid2) {
    [DllImport("user32.dll")]
    private static extern short GetAsyncKeyState(int vKey);
    public static bool IsPressed(int vKey) { return (GetAsyncKeyState(vKey) & 0x8000) != 0; }
}
"@

if (-not ([System.Management.Automation.PSTypeName]$script:uid1).Type) {
    Add-Type -TypeDefinition $nativeCode
}

$state = @{
    leftActive     = $false
    rightActive    = $false
    leftCps        = 10
    rightCps       = 10
    leftVK         = 0
    rightVK        = 0
    waitingLeft    = $false
    waitingRight   = $false
    skipToggleL    = $false
    skipToggleR    = $false
    leftTimer      = $null
    rightTimer     = $null
    pollTimer      = $null
    leftBarDrag    = $false
    rightBarDrag   = $false
    formDrag       = $false
    formDragOrigin = $null
    prevKeyL       = $false
    prevKeyR       = $false
    bgImage        = $null
}

$keyMap = @{
    'F1'=0x70;'F2'=0x71;'F3'=0x72;'F4'=0x73;'F5'=0x74;'F6'=0x75
    'F7'=0x76;'F8'=0x77;'F9'=0x78;'F10'=0x79;'F11'=0x7A;'F12'=0x7B
    'A'=0x41;'B'=0x42;'C'=0x43;'D'=0x44;'E'=0x45;'F'=0x46
    'G'=0x47;'H'=0x48;'I'=0x49;'J'=0x4A;'K'=0x4B;'L'=0x4C
    'M'=0x4D;'N'=0x4E;'O'=0x4F;'P'=0x50;'Q'=0x51;'R'=0x52
    'S'=0x53;'T'=0x54;'U'=0x55;'V'=0x56;'W'=0x57;'X'=0x58
    'Y'=0x59;'Z'=0x5A
    'D0'=0x30;'D1'=0x31;'D2'=0x32;'D3'=0x33;'D4'=0x34
    'D5'=0x35;'D6'=0x36;'D7'=0x37;'D8'=0x38;'D9'=0x39
    'Space'=0x20;'Shift'=0x10;'Control'=0x11;'Alt'=0x12
    'XButton1'=0x05;'XButton2'=0x06
}

$imgPath = Join-Path $PSScriptRoot "clicker.jpg"
if (-not $PSScriptRoot -or -not (Test-Path $imgPath)) { 
    $imgPath = "c:\Users\Efe\Desktop\Clicker\clicker.jpg" 
}

if (Test-Path $imgPath) {
    try {
        $bytes = [System.IO.File]::ReadAllBytes($imgPath)
        $ms = New-Object System.IO.MemoryStream(@(,$bytes))
        $state.bgImage = [System.Drawing.Image]::FromStream($ms)
    } catch {}
}

$form = New-Object System.Windows.Forms.Form
$form.Text            = ''
$form.Size            = New-Object System.Drawing.Size(400, 380)
$form.StartPosition   = 'CenterScreen'
$form.BackColor       = [System.Drawing.Color]::Black
$form.FormBorderStyle = 'None'
$form.MaximizeBox     = $false
$form.MinimizeBox     = $false
$form.ShowInTaskbar   = $true
$form.KeyPreview      = $true
$form.TopMost         = $true

$header = New-Object System.Windows.Forms.Panel
$header.Location  = New-Object System.Drawing.Point(0, 0)
$header.Size      = New-Object System.Drawing.Size(400, 40)
$header.BackColor = [System.Drawing.Color]::Transparent
$form.Controls.Add($header)

$btnMin = New-Object System.Windows.Forms.Button
$btnMin.Text      = [char]0x2500
$btnMin.Location  = New-Object System.Drawing.Point(340, 5)
$btnMin.Size      = New-Object System.Drawing.Size(25, 25)
$btnMin.FlatStyle = 'Flat'
$btnMin.FlatAppearance.BorderSize = 0
$btnMin.BackColor = [System.Drawing.Color]::Transparent
$btnMin.ForeColor = [System.Drawing.Color]::Gray
$btnMin.Font      = New-Object System.Drawing.Font('Segoe UI', 10, [System.Drawing.FontStyle]::Regular)
$btnMin.Add_MouseEnter({ $btnMin.ForeColor = [System.Drawing.Color]::White })
$btnMin.Add_MouseLeave({ $btnMin.ForeColor = [System.Drawing.Color]::Gray })
$btnMin.Add_Click({ $form.WindowState = 'Minimized' })
$header.Controls.Add($btnMin)

$btnClose = New-Object System.Windows.Forms.Button
$btnClose.Text      = [char]0x00D7
$btnClose.Location  = New-Object System.Drawing.Point(370, 5)
$btnClose.Size      = New-Object System.Drawing.Size(25, 25)
$btnClose.FlatStyle = 'Flat'
$btnClose.FlatAppearance.BorderSize = 0
$btnClose.BackColor = [System.Drawing.Color]::Transparent
$btnClose.ForeColor = [System.Drawing.Color]::Gray
$btnClose.Font      = New-Object System.Drawing.Font('Segoe UI', 12, [System.Drawing.FontStyle]::Regular)
$btnClose.Add_MouseEnter({ $btnClose.ForeColor = [System.Drawing.Color]::White })
$btnClose.Add_MouseLeave({ $btnClose.ForeColor = [System.Drawing.Color]::Gray })
$btnClose.Add_Click({
    if ($state.leftTimer)  { $state.leftTimer.Stop();  $state.leftTimer.Dispose() }
    if ($state.rightTimer) { $state.rightTimer.Stop(); $state.rightTimer.Dispose() }
    if ($state.pollTimer)  { $state.pollTimer.Stop();  $state.pollTimer.Dispose() }
    $form.Close()
})
$header.Controls.Add($btnClose)

$lblTitle = New-Object System.Windows.Forms.Label
$lblTitle.Text      = 'altair clicker'
$lblTitle.Location  = New-Object System.Drawing.Point(15, 10)
$lblTitle.Size      = New-Object System.Drawing.Size(300, 25)
$lblTitle.Font      = New-Object System.Drawing.Font('Segoe UI Semilight', 12, [System.Drawing.FontStyle]::Regular)
$lblTitle.ForeColor = [System.Drawing.Color]::White
$lblTitle.TextAlign = 'MiddleLeft'
$lblTitle.BackColor = [System.Drawing.Color]::Transparent
$header.Controls.Add($lblTitle)

$ctrlPanel = New-Object System.Windows.Forms.Panel
$ctrlPanel.Location  = New-Object System.Drawing.Point(0, 70)
$ctrlPanel.Size      = New-Object System.Drawing.Size(400, 300)
$ctrlPanel.BackColor = [System.Drawing.Color]::Transparent
$form.Controls.Add($ctrlPanel)

$lblLeft = New-Object System.Windows.Forms.Label
$lblLeft.Text      = 'left click'
$lblLeft.Location  = New-Object System.Drawing.Point(0, 10)
$lblLeft.Size      = New-Object System.Drawing.Size(400, 20)
$lblLeft.Font      = New-Object System.Drawing.Font('Segoe UI Semilight', 10, [System.Drawing.FontStyle]::Regular)
$lblLeft.ForeColor = [System.Drawing.Color]::Gray
$lblLeft.TextAlign = 'MiddleCenter'
$ctrlPanel.Controls.Add($lblLeft)

$btnLeftKey = New-Object System.Windows.Forms.Button
$btnLeftKey.Text      = '[ unbound ]'
$btnLeftKey.Location  = New-Object System.Drawing.Point(125, 40)
$btnLeftKey.Size      = New-Object System.Drawing.Size(150, 30)
$btnLeftKey.FlatStyle = 'Flat'
$btnLeftKey.BackColor = [System.Drawing.Color]::Black
$btnLeftKey.ForeColor = [System.Drawing.Color]::White
$btnLeftKey.Font      = New-Object System.Drawing.Font('Segoe UI', 9, [System.Drawing.FontStyle]::Regular)
$btnLeftKey.FlatAppearance.BorderColor = [System.Drawing.Color]::Gray
$btnLeftKey.FlatAppearance.BorderSize  = 1
$btnLeftKey.Add_MouseEnter({ if ($btnLeftKey.Text -ne '[ awaiting ]' -and -not $state.leftActive) { $btnLeftKey.BackColor = [System.Drawing.Color]::FromArgb(30, 30, 30) } })
$btnLeftKey.Add_MouseLeave({ if ($btnLeftKey.Text -ne '[ awaiting ]' -and -not $state.leftActive) { $btnLeftKey.BackColor = [System.Drawing.Color]::Black } })
$btnLeftKey.Add_Click({
    $state.waitingLeft = $true
    $btnLeftKey.Text      = '[ awaiting ]'
    $btnLeftKey.BackColor = [System.Drawing.Color]::White
    $btnLeftKey.ForeColor = [System.Drawing.Color]::Black
    $form.Focus()
})
$ctrlPanel.Controls.Add($btnLeftKey)

$lblLeftCps = New-Object System.Windows.Forms.Label
$lblLeftCps.Text      = 'cps:'
$lblLeftCps.Location  = New-Object System.Drawing.Point(140, 85)
$lblLeftCps.Size      = New-Object System.Drawing.Size(50, 25)
$lblLeftCps.Font      = New-Object System.Drawing.Font('Segoe UI Semilight', 10, [System.Drawing.FontStyle]::Regular)
$lblLeftCps.ForeColor = [System.Drawing.Color]::Gray
$lblLeftCps.TextAlign = 'MiddleRight'
$ctrlPanel.Controls.Add($lblLeftCps)

$txtLeftCps = New-Object System.Windows.Forms.TextBox
$txtLeftCps.Text = $state.leftCps.ToString()
$txtLeftCps.Location = New-Object System.Drawing.Point(195, 87)
$txtLeftCps.Size = New-Object System.Drawing.Size(65, 25)
$txtLeftCps.BackColor = [System.Drawing.Color]::Black
$txtLeftCps.ForeColor = [System.Drawing.Color]::White
$txtLeftCps.BorderStyle = 'FixedSingle'
$txtLeftCps.Font = New-Object System.Drawing.Font('Segoe UI', 10, [System.Drawing.FontStyle]::Regular)
$txtLeftCps.TextAlign = 'Center'
$txtLeftCps.Add_TextChanged({
    $val = 0
    if ([int]::TryParse($txtLeftCps.Text, [ref]$val)) {
        if ($val -lt 1) { $val = 1 }
        if ($val -gt 500) { $val = 500 }
        $state.leftCps = $val
        if ($state.leftActive) {
            if ($state.leftTimer) { $state.leftTimer.Interval = [math]::Max(1, [int](1000.0 / $state.leftCps)) }
        }
    }
})
$ctrlPanel.Controls.Add($txtLeftCps)

$lblRight = New-Object System.Windows.Forms.Label
$lblRight.Text      = 'right click'
$lblRight.Location  = New-Object System.Drawing.Point(0, 150)
$lblRight.Size      = New-Object System.Drawing.Size(400, 20)
$lblRight.Font      = New-Object System.Drawing.Font('Segoe UI Semilight', 10, [System.Drawing.FontStyle]::Regular)
$lblRight.ForeColor = [System.Drawing.Color]::Gray
$lblRight.TextAlign = 'MiddleCenter'
$ctrlPanel.Controls.Add($lblRight)

$btnRightKey = New-Object System.Windows.Forms.Button
$btnRightKey.Text      = '[ unbound ]'
$btnRightKey.Location  = New-Object System.Drawing.Point(125, 180)
$btnRightKey.Size      = New-Object System.Drawing.Size(150, 30)
$btnRightKey.FlatStyle = 'Flat'
$btnRightKey.BackColor = [System.Drawing.Color]::Black
$btnRightKey.ForeColor = [System.Drawing.Color]::White
$btnRightKey.Font      = New-Object System.Drawing.Font('Segoe UI', 9, [System.Drawing.FontStyle]::Regular)
$btnRightKey.FlatAppearance.BorderColor = [System.Drawing.Color]::Gray
$btnRightKey.FlatAppearance.BorderSize  = 1
$btnRightKey.Add_MouseEnter({ if ($btnRightKey.Text -ne '[ awaiting ]' -and -not $state.rightActive) { $btnRightKey.BackColor = [System.Drawing.Color]::FromArgb(30, 30, 30) } })
$btnRightKey.Add_MouseLeave({ if ($btnRightKey.Text -ne '[ awaiting ]' -and -not $state.rightActive) { $btnRightKey.BackColor = [System.Drawing.Color]::Black } })
$btnRightKey.Add_Click({
    $state.waitingRight = $true
    $btnRightKey.Text      = '[ awaiting ]'
    $btnRightKey.BackColor = [System.Drawing.Color]::White
    $btnRightKey.ForeColor = [System.Drawing.Color]::Black
    $form.Focus()
})
$ctrlPanel.Controls.Add($btnRightKey)

$lblRightCps = New-Object System.Windows.Forms.Label
$lblRightCps.Text      = 'cps:'
$lblRightCps.Location  = New-Object System.Drawing.Point(140, 225)
$lblRightCps.Size      = New-Object System.Drawing.Size(50, 25)
$lblRightCps.Font      = New-Object System.Drawing.Font('Segoe UI Semilight', 10, [System.Drawing.FontStyle]::Regular)
$lblRightCps.ForeColor = [System.Drawing.Color]::Gray
$lblRightCps.TextAlign = 'MiddleRight'
$ctrlPanel.Controls.Add($lblRightCps)

$txtRightCps = New-Object System.Windows.Forms.TextBox
$txtRightCps.Text = $state.rightCps.ToString()
$txtRightCps.Location = New-Object System.Drawing.Point(195, 227)
$txtRightCps.Size = New-Object System.Drawing.Size(65, 25)
$txtRightCps.BackColor = [System.Drawing.Color]::Black
$txtRightCps.ForeColor = [System.Drawing.Color]::White
$txtRightCps.BorderStyle = 'FixedSingle'
$txtRightCps.Font = New-Object System.Drawing.Font('Segoe UI', 10, [System.Drawing.FontStyle]::Regular)
$txtRightCps.TextAlign = 'Center'
$txtRightCps.Add_TextChanged({
    $val = 0
    if ([int]::TryParse($txtRightCps.Text, [ref]$val)) {
        if ($val -lt 1) { $val = 1 }
        if ($val -gt 500) { $val = 500 }
        $state.rightCps = $val
        if ($state.rightActive) {
            if ($state.rightTimer) { $state.rightTimer.Interval = [math]::Max(1, [int](1000.0 / $state.rightCps)) }
        }
    }
})
$ctrlPanel.Controls.Add($txtRightCps)

$form.Add_MouseDown({
    param($s, $e)
    if ($e.Button -eq [System.Windows.Forms.MouseButtons]::Left) {
        $state.formDrag = $true
        $state.formDragOrigin = $e.Location
        $form.Focus()
    }
})
$form.Add_MouseMove({
    param($s, $e)
    if ($state.formDrag) {
        $form.Location = New-Object System.Drawing.Point(
            ($form.Location.X + $e.X - $state.formDragOrigin.X),
            ($form.Location.Y + $e.Y - $state.formDragOrigin.Y)
        )
    }
})
$form.Add_MouseUp({ $state.formDrag = $false })

$header.Add_MouseDown({
    param($s, $e)
    if ($e.Button -eq [System.Windows.Forms.MouseButtons]::Left) {
        $state.formDrag = $true
        $state.formDragOrigin = New-Object System.Drawing.Point($e.X, $e.Y)
        $form.Focus()
    }
})
$header.Add_MouseMove({
    param($s, $e)
    if ($state.formDrag) {
        $form.Location = New-Object System.Drawing.Point(
            ($form.Location.X + $e.X - $state.formDragOrigin.X),
            ($form.Location.Y + $e.Y - $state.formDragOrigin.Y)
        )
    }
})
$header.Add_MouseUp({ $state.formDrag = $false })

function Toggle-Left {
    $state.leftActive = -not $state.leftActive
    if ($state.leftActive) {
        $btnLeftKey.BackColor = [System.Drawing.Color]::White
        $btnLeftKey.ForeColor = [System.Drawing.Color]::Black
        if ($state.leftTimer) { $state.leftTimer.Stop(); $state.leftTimer.Dispose() }
        $state.leftTimer = New-Object System.Windows.Forms.Timer
        $state.leftTimer.Interval = [math]::Max(1, [int](1000.0 / $state.leftCps))
        $state.leftTimer.Add_Tick({ Invoke-Expression "[$($script:uid1)]::ClickLeft()" })
        $state.leftTimer.Start()
    } else {
        $btnLeftKey.BackColor = [System.Drawing.Color]::Black
        $btnLeftKey.ForeColor = [System.Drawing.Color]::White
        if ($state.leftTimer) { $state.leftTimer.Stop() }
    }
}

function Toggle-Right {
    $state.rightActive = -not $state.rightActive
    if ($state.rightActive) {
        $btnRightKey.BackColor = [System.Drawing.Color]::White
        $btnRightKey.ForeColor = [System.Drawing.Color]::Black
        if ($state.rightTimer) { $state.rightTimer.Stop(); $state.rightTimer.Dispose() }
        $state.rightTimer = New-Object System.Windows.Forms.Timer
        $state.rightTimer.Interval = [math]::Max(1, [int](1000.0 / $state.rightCps))
        $state.rightTimer.Add_Tick({ Invoke-Expression "[$($script:uid1)]::ClickRight()" })
        $state.rightTimer.Start()
    } else {
        $btnRightKey.BackColor = [System.Drawing.Color]::Black
        $btnRightKey.ForeColor = [System.Drawing.Color]::White
        if ($state.rightTimer) { $state.rightTimer.Stop() }
    }
}

$form.Add_KeyDown({
    param($s, $e)
    $ks = $e.KeyCode.ToString()
    if ($state.waitingLeft) {
        if ($keyMap.ContainsKey($ks)) {
            $state.leftVK         = $keyMap[$ks]
            $btnLeftKey.Text      = "[ $ks ]".ToLower()
            $btnLeftKey.BackColor = [System.Drawing.Color]::Black
            $btnLeftKey.ForeColor = [System.Drawing.Color]::White
            $state.waitingLeft  = $false
            $state.skipToggleL  = $true
        }
    } elseif ($state.waitingRight) {
        if ($keyMap.ContainsKey($ks)) {
            $state.rightVK         = $keyMap[$ks]
            $btnRightKey.Text      = "[ $ks ]".ToLower()
            $btnRightKey.BackColor = [System.Drawing.Color]::Black
            $btnRightKey.ForeColor = [System.Drawing.Color]::White
            $state.waitingRight = $false
            $state.skipToggleR  = $true
        }
    }
})

$state.pollTimer = New-Object System.Windows.Forms.Timer
$state.pollTimer.Interval = 50

function Check-MouseBind {
    param($btnName)
    if ($state.waitingLeft) {
        $state.leftVK = $keyMap[$btnName]
        $btnLeftKey.Text = "[ $btnName ]".ToLower()
        $btnLeftKey.BackColor = [System.Drawing.Color]::Black
        $btnLeftKey.ForeColor = [System.Drawing.Color]::White
        $state.waitingLeft = $false
        $state.skipToggleL = $true
    } elseif ($state.waitingRight) {
        $state.rightVK = $keyMap[$btnName]
        $btnRightKey.Text = "[ $btnName ]".ToLower()
        $btnRightKey.BackColor = [System.Drawing.Color]::Black
        $btnRightKey.ForeColor = [System.Drawing.Color]::White
        $state.waitingRight = $false
        $state.skipToggleR = $true
    }
}

$state.pollTimer.Add_Tick({
    if ($state.waitingLeft -or $state.waitingRight) {
        $x1 = Invoke-Expression "[$($script:uid2)]::IsPressed(0x05)"
        $x2 = Invoke-Expression "[$($script:uid2)]::IsPressed(0x06)"
        if ($x1) { Check-MouseBind 'XButton1' }
        elseif ($x2) { Check-MouseBind 'XButton2' }
    }

    if ($state.leftVK -ne 0) {
        $pressed = Invoke-Expression "[$($script:uid2)]::IsPressed($($state.leftVK))"
        if ($pressed -and -not $state.prevKeyL) {
            if (-not $state.skipToggleL) { Toggle-Left } else { $state.skipToggleL = $false }
            $state.prevKeyL = $true
        } elseif (-not $pressed) {
            $state.prevKeyL = $false
        }
    }
    if ($state.rightVK -ne 0) {
        $pressed = Invoke-Expression "[$($script:uid2)]::IsPressed($($state.rightVK))"
        if ($pressed -and -not $state.prevKeyR) {
            if (-not $state.skipToggleR) { Toggle-Right } else { $state.skipToggleR = $false }
            $state.prevKeyR = $true
        } elseif (-not $pressed) {
            $state.prevKeyR = $false
        }
    }
})
$state.pollTimer.Start()

$form.Add_FormClosing({
    if ($state.leftTimer)  { $state.leftTimer.Stop();  $state.leftTimer.Dispose() }
    if ($state.rightTimer) { $state.rightTimer.Stop(); $state.rightTimer.Dispose() }
    if ($state.pollTimer)  { $state.pollTimer.Stop();  $state.pollTimer.Dispose() }
    if ($state.bgImage)    { $state.bgImage.Dispose() }
})

[void]$form.ShowDialog()