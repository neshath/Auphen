# A small window with known buttons. Every click is written to the file given as an argument.
param([string]$Log)
Add-Type -AssemblyName System.Windows.Forms, System.Drawing
Set-Content -Path $Log -Value $null
$area = [System.Windows.Forms.Screen]::PrimaryScreen.Bounds
$form = New-Object System.Windows.Forms.Form
$form.Text = 'Auphen sample'
$form.StartPosition = 'Manual'
$form.Bounds = New-Object System.Drawing.Rectangle(20, 20, ($area.Width - 40), ($area.Height - 100))
function Add-Buttons($titles, $top, $anchor) {
    $left = 30
    foreach ($title in $titles) {
        $button = New-Object System.Windows.Forms.Button
        $button.Text = $title
        $button.Bounds = New-Object System.Drawing.Rectangle($left, $top, 76, 30)
        $button.Anchor = $anchor
        $button.Add_Click({ Add-Content -Path $Log -Value $this.Text })
        $form.Controls.Add($button)
        $left += 84
    }
}
Add-Buttons @('New', 'Open', 'Save', 'Share', 'Export', 'Print', 'Undo', 'Redo') 30 'Top, Left'
Add-Buttons @('Delete', 'Cancel', 'Send', 'Close') ($form.ClientSize.Height - 50) 'Bottom, Left'
$form.TopMost = $true
$form.Add_Shown({ $form.Activate() })
[System.Windows.Forms.Application]::Run($form)
