using System;
using System.Diagnostics;
using System.IO;
using System.Windows.Forms;

internal static class Update {
    [STAThread]
    private static void Main() {
        try {
            var exe = Path.Combine(AppDomain.CurrentDomain.BaseDirectory, "My Watch.exe");
            if (!File.Exists(exe))
                throw new FileNotFoundException("My Watch.exe not found. Please reinstall My Watch.");
            Process.Start(new ProcessStartInfo(exe, "--check-update") {
                UseShellExecute = false,
                WorkingDirectory = AppDomain.CurrentDomain.BaseDirectory
            });
        } catch (Exception ex) {
            MessageBox.Show(ex.Message, "My Watch Update", MessageBoxButtons.OK, MessageBoxIcon.Error);
        }
    }
}
