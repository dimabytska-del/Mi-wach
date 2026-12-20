using System;
using System.IO;
using System.Collections.Generic;
using System.Text;
using System.Diagnostics;

// Only delete recognized packaged My Watch files, never an arbitrary tree.
// Called after the replacement files are staged and verified, before registration.
internal static class Cleanup
{
    static readonly string[] RootFiles = {
        "My Watch.exe", "Update.exe", "Uninstall My Watch.exe", "uninstallerIcon.ico",
        "chrome_100_percent.pak", "chrome_200_percent.pak", "d3dcompiler_47.dll",
        "ffmpeg.dll", "icudtl.dat", "libEGL.dll", "libGLESv2.dll", "resources.pak",
        "snapshot_blob.bin", "v8_context_snapshot.bin", "vk_swiftshader.dll",
        "vk_swiftshader_icd.json", "vulkan-1.dll", "LICENSE.electron.txt",
        "LICENSES.chromium.html", "resources\\app.asar", "resources\\elevate.exe", "resources\\app-update.yml"
    };
    static readonly string[] Languages = ("af am ar bg bn ca cs da de el en-GB en-US es es-419 et fa fi fil fr gu he hi hr hu id it ja kn ko lt lv ml mr ms nb nl pl pt-BR pt-PT ro ru sk sl sr sv sw ta te th tr uk ur vi zh-CN zh-TW").Split(' ');
    static readonly StringComparison CI = StringComparison.OrdinalIgnoreCase;
    static StreamWriter log;
    static string progress;
    static void Event(string step, string state)
    {
        try { File.AppendAllText(progress, step + "|" + state + Environment.NewLine, Encoding.ASCII); } catch { }
    }
    static List<string> ProgramFiles()
    {
        var list = new List<string>(RootFiles);
        foreach (string lang in Languages) list.Add("locales\\" + lang + ".pak");
        return list;
    }
    static List<string> Remaining(string old)
    {
        var list = new List<string>();
        foreach (string relative in ProgramFiles())
        {
            string path = Path.Combine(old, relative);
            try {
                CheckAncestors(Path.GetDirectoryName(path));
                File.GetAttributes(path);
                list.Add(relative);
                Write("Remaining: " + path);
            } catch (FileNotFoundException) { }
              catch (DirectoryNotFoundException) { }
              catch (Exception ex) { list.Add(relative); Write("Remaining: " + path + " -- " + ex.Message); }
        }
        return list;
    }
    static bool RetryChoice(string policy, string ui, int count)
    {
        if (policy == "retry") return true;
        if (policy != "ask") return false;
        try {
            using (Process p = Process.Start(new ProcessStartInfo(ui, "--remains " + count) { UseShellExecute = false }))
            { p.WaitForExit(); return p.ExitCode == 10; }
        } catch (Exception ex) { Write("Residual-consent UI unavailable: " + ex.Message); return false; }
    }

    static void Write(string msg) { if (log != null) { log.WriteLine(msg); log.Flush(); } }
    static string Canonical(string p)
    {
        if (String.IsNullOrEmpty(p) || p.Length < 4 || p[1] != ':' || p[2] != '\\' || p.IndexOf(':', 2) >= 0)
            throw new IOException("Not an absolute local directory");
        string result = Path.GetFullPath(p).TrimEnd('\\');
        if (result.Length <= 3) throw new IOException("Drive root");
        return result;
    }
    static bool Within(string a, string b) { return a.Equals(b, CI) || a.StartsWith(b + "\\", CI); }
    static bool Reparse(string path) { return (File.GetAttributes(path) & FileAttributes.ReparsePoint) != 0; }
    static bool IsFile(string path)
    {
        try {
            var a = File.GetAttributes(path);
            return (a & (FileAttributes.Directory | FileAttributes.ReparsePoint)) == 0;
        } catch (FileNotFoundException) { return false; }
          catch (DirectoryNotFoundException) { return false; }
    }
    static void CheckAncestors(string path)
    {
        for (DirectoryInfo d = new DirectoryInfo(path); d != null; d = d.Parent)
            if (Reparse(d.FullName)) throw new IOException("Reparse point: " + d.FullName);
    }
    static void CheckProtected(string old)
    {
        foreach (Environment.SpecialFolder f in new[] {
            Environment.SpecialFolder.Windows, Environment.SpecialFolder.System,
            Environment.SpecialFolder.ProgramFiles, Environment.SpecialFolder.ProgramFilesX86,
            Environment.SpecialFolder.UserProfile, Environment.SpecialFolder.ApplicationData,
            Environment.SpecialFolder.LocalApplicationData, Environment.SpecialFolder.CommonApplicationData
        })
        {
            string p = Environment.GetFolderPath(f).TrimEnd('\\');
            if (p.Length > 3 && (Within(p, old) ||
                ((f == Environment.SpecialFolder.Windows || f == Environment.SpecialFolder.System) && Within(old, p))))
                throw new IOException("Protected directory: " + old);
        }
    }
    static void Remove(string old, string relative)
    {
        string p = Path.Combine(old, relative);
        try {
            CheckAncestors(Path.GetDirectoryName(p));
            var a = File.GetAttributes(p);
            if ((a & (FileAttributes.ReparsePoint | FileAttributes.Directory)) != 0)
                throw new IOException("Not a regular file");
            File.Delete(p);
            Write("Removed: " + p);
        } catch (FileNotFoundException) { }
          catch (DirectoryNotFoundException) { }
          catch (Exception ex) { Write("Remaining: " + p + " -- " + ex.Message); }
    }
    static void EmptyDirectory(string p)
    {
        try {
            if (!Directory.Exists(p)) return;
            CheckAncestors(p);
            if (Directory.GetFileSystemEntries(p).Length == 0) Directory.Delete(p, false);
            else Write("Preserved nonempty directory: " + p);
        } catch (Exception ex) { Write("Cannot remove directory: " + p + " -- " + ex.Message); }
    }
    static int Main(string[] args)
    {
        if (args.Length != 6) return 2;
        progress = args[3];
        try {
            log = new StreamWriter(args[2], false, new UTF8Encoding(false));
            string old = Canonical(args[0]), current = Canonical(args[1]);
            Write("Old: " + old); Write("New: " + current);
            if (Within(old, current) || Within(current, old)) throw new IOException("Overlapping install paths");
            CheckProtected(old);
            CheckAncestors(current);
            CheckAncestors(Path.Combine(current, "resources"));
            if (!IsFile(Path.Combine(current, "My Watch.exe")) ||
                !IsFile(Path.Combine(current, "resources\\app.asar")) ||
                !IsFile(Path.Combine(current, "Uninstall My Watch.exe")))
                throw new IOException("New installation is not complete");
            if (!Directory.Exists(old)) { Write("Old directory is absent."); Event("remove", "done"); Event("scan", "done"); Event("remains", "skip"); return 0; }
            CheckAncestors(old);
            string resources = Path.Combine(old, "resources");
            if (Directory.Exists(resources)) CheckAncestors(resources);
            if (!IsFile(Path.Combine(old, "My Watch.exe")) &&
                !IsFile(Path.Combine(old, "Uninstall My Watch.exe")) &&
                !IsFile(Path.Combine(old, "resources\\app.asar")) &&
                !(Path.GetFileName(old).StartsWith("My Watch", CI) && IsFile(Path.Combine(old, "uninstallerIcon.ico"))))
                throw new IOException("No recognized old My Watch files");
            Event("remove", "active");
            foreach (string file in ProgramFiles()) Remove(old, file);
            Event("remove", "done");
            Event("scan", "active");
            List<string> remaining = Remaining(old);
            Event("scan", "done");
            if (remaining.Count > 0) {
                Event("remains", "ask");
                if (RetryChoice(args[4], args[5], remaining.Count)) {
                    Write("Residual cleanup explicitly approved.");
                    Event("remains", "active");
                    // Retain the original validated path and never broaden the allowlist.
                    CheckAncestors(old);
                    foreach (string file in remaining) Remove(old, file);
                    remaining = Remaining(old);
                    Event("remains", remaining.Count == 0 ? "done" : "warn");
                } else {
                    Write("Residual cleanup declined; remaining known files preserved.");
                    Event("remains", "warn");
                }
            } else {
                Event("remains", "skip");
            }
            EmptyDirectory(Path.Combine(old, "resources"));
            EmptyDirectory(Path.Combine(old, "locales"));
            EmptyDirectory(old);
            Write(remaining.Count == 0 ? "Known old program files removed; other files preserved." : "Some old files could not be removed.");
            return remaining.Count == 0 ? 0 : 1;
        } catch (Exception ex) { Write("Cleanup refused: " + ex.Message); return 2; }
        finally { if (log != null) log.Dispose(); }
    }
}
