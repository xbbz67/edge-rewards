using System;
using System.Diagnostics;
using System.IO;
using System.Windows.Forms;

internal static class Launcher
{
    [STAThread]
    private static int Main(string[] args)
    {
        string root = AppDomain.CurrentDomain.BaseDirectory;
        string script = Path.Combine(root, "scripts", "launch.ps1");
        bool valid = File.Exists(script) && File.Exists(Path.Combine(root, "app", "app.ps1"))
            && File.Exists(Path.Combine(root, "scripts", "configure-runtime.ps1"))
            && File.Exists(Path.Combine(root, "scripts", "setup.ps1"));
        if (args.Length == 1 && args[0] == "--check") return valid ? 0 : 2;
        try
        {
            if (!valid) throw new FileNotFoundException("Keep Edge Rewards.exe in the app folder with app/ and scripts/.");
            var start = new ProcessStartInfo();
            start.FileName = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.System),
                "WindowsPowerShell", "v1.0", "powershell.exe");
            start.Arguments = "-NoProfile -ExecutionPolicy Bypass -STA -File \"" + script + "\"";
            start.WorkingDirectory = root;
            start.UseShellExecute = false;
            start.CreateNoWindow = true;
            start.WindowStyle = ProcessWindowStyle.Hidden;
            Process.Start(start);
            return 0;
        }
        catch (Exception error)
        {
            MessageBox.Show(error.Message, "Edge Rewards", MessageBoxButtons.OK, MessageBoxIcon.Error);
            return 1;
        }
    }
}
