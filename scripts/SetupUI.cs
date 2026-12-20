using System;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Imaging;
using System.IO;
using System.Diagnostics;
using System.Reflection;
using System.Windows.Forms;

// A native Windows dialog for each independent consent. No external network
// requests, no changes to user data; only NSIS acts on the returned choice.
internal static class SetupUI
{
    static readonly Color Ink = Color.FromArgb(29, 24, 55);
    static readonly Color Muted = Color.FromArgb(100, 94, 125);
    static readonly Color Purple = Color.FromArgb(112, 76, 222);
    static readonly Color Surface = Color.FromArgb(248, 246, 255);
    static readonly Color Navy = Color.FromArgb(21, 17, 47);

    static Image Logo()
    {
        using (Stream stream = Assembly.GetExecutingAssembly().GetManifestResourceStream("NovaWatchLogo"))
        using (Image image = Image.FromStream(stream))
            return new Bitmap(image);
    }
    static void DrawLogo(Graphics g, Image logo, Rectangle target)
    {
        g.InterpolationMode = InterpolationMode.HighQualityBicubic;
        float scale = Math.Min((float)target.Width / logo.Width, (float)target.Height / logo.Height);
        int w = (int)(logo.Width * scale), h = (int)(logo.Height * scale);
        g.DrawImage(logo, new Rectangle(target.X + (target.Width - w) / 2, target.Y + (target.Height - h) / 2, w, h));
    }
    static void Text(Graphics g, string value, float size, FontStyle style, Color color, Rectangle rect)
    {
        using (Font font = new Font("Segoe UI", size, style, GraphicsUnit.Pixel))
        using (Brush brush = new SolidBrush(color))
        using (StringFormat fmt = new StringFormat { Alignment = StringAlignment.Center, LineAlignment = StringAlignment.Center })
            g.DrawString(value, font, brush, rect, fmt);
    }
    static void Brand(Graphics g, Rectangle rect, Image logo, bool header)
    {
        using (LinearGradientBrush gradient = new LinearGradientBrush(rect, Navy, Color.FromArgb(69, 33, 135), 55f))
            g.FillRectangle(gradient, rect);
        g.SmoothingMode = SmoothingMode.AntiAlias;
        using (Pen pen = new Pen(Color.FromArgb(36, 211, 176, 255), 1.5f))
        {
            for (int i = 0; i < 4; i++)
                g.DrawEllipse(pen, rect.Width - 95 - i * 18, rect.Height - 90 - i * 12, 125 + i * 36, 125 + i * 24);
        }
        if (header)
        {
            DrawLogo(g, logo, new Rectangle(9, 8, 41, 41));
            Text(g, "Nova Watch", 13, FontStyle.Bold, Color.White, new Rectangle(54, 7, 92, 23));
            Text(g, "My Watch", 10, FontStyle.Regular, Color.FromArgb(217, 202, 255), new Rectangle(54, 29, 92, 18));
        }
        else
        {
            DrawLogo(g, logo, new Rectangle((rect.Width - 100) / 2, 35, 100, 100));
            Text(g, "Nova Watch", 19, FontStyle.Bold, Color.White, new Rectangle(6, 148, rect.Width - 12, 28));
            Text(g, "My Watch", 13, FontStyle.Regular, Color.FromArgb(219, 205, 255), new Rectangle(6, 178, rect.Width - 12, 24));
        }
    }
    static void Art(string dir)
    {
        Directory.CreateDirectory(dir);
        using (Image logo = Logo())
        {
            using (Bitmap bitmap = new Bitmap(150, 57, PixelFormat.Format24bppRgb))
            {
                using (Graphics graphics = Graphics.FromImage(bitmap)) Brand(graphics, new Rectangle(0, 0, 150, 57), logo, true);
                bitmap.Save(Path.Combine(dir, "installerHeader.bmp"), ImageFormat.Bmp);
            }
            using (Bitmap bitmap = new Bitmap(164, 314, PixelFormat.Format24bppRgb))
            {
                using (Graphics graphics = Graphics.FromImage(bitmap)) Brand(graphics, new Rectangle(0, 0, 164, 314), logo, false);
                bitmap.Save(Path.Combine(dir, "installerSidebar.bmp"), ImageFormat.Bmp);
            }
        }
    }
    static Label LabelAt(Control parent, string text, int x, int y, int w, int h, float size, FontStyle style, Color color)
    {
        Label label = new Label { Text = text, Location = new Point(x, y), Size = new Size(w, h),
            Font = new Font("Segoe UI", size, style), ForeColor = color, BackColor = Color.Transparent };
        parent.Controls.Add(label);
        return label;
    }
    static Button Choice(Form form, string name, string text, int x, int w, Color background, Color foreground, bool primary)
    {
        Button button = new Button { Name = name, AccessibleName = text, Text = text, Location = new Point(x, 355),
            Size = new Size(w, 44), FlatStyle = FlatStyle.Flat, BackColor = background, ForeColor = foreground,
            Font = new Font("Segoe UI", 10.5f, FontStyle.Bold), Cursor = Cursors.Hand, UseVisualStyleBackColor = false };
        button.FlatAppearance.BorderSize = primary ? 0 : 1;
        button.FlatAppearance.BorderColor = Color.FromArgb(218, 210, 242);
        form.Controls.Add(button);
        return button;
    }
    static int Ask(string mode, string version, bool hasData, bool priorInstall)
    {
        bool removal = mode == "remove";
        int answer = 12; // closed, Esc, cancel, or any unexpected failure
        using (Image logo = Logo())
        using (Form form = new Form())
        {
            form.Text = "Nova Watch — " + (removal ? "Видалення старої версії" : "Перенесення даних");
            form.Name = removal ? "MWRemovalConsent" : "MWMigrationConsent";
            form.Icon = Icon.ExtractAssociatedIcon(Application.ExecutablePath);
            form.StartPosition = FormStartPosition.CenterScreen;
            form.FormBorderStyle = FormBorderStyle.FixedDialog;
            form.MaximizeBox = false;
            form.MinimizeBox = false;
            form.TopMost = true;
            form.AutoScaleDimensions = new SizeF(96f, 96f);
            form.AutoScaleMode = AutoScaleMode.Dpi;
            form.ClientSize = new Size(704, 430);
            form.BackColor = Color.White;
            Panel rail = new Panel { Location = new Point(0, 0), Size = new Size(160, 430), BackColor = Navy };
            rail.Paint += delegate(object sender, PaintEventArgs e) { Brand(e.Graphics, rail.ClientRectangle, logo, false); };
            form.Controls.Add(rail);
            string step = removal ? "Крок 1 з 2  •  Стара версія" : priorInstall ? "Крок 2 з 2  •  Дані" : "Перенесення даних";
            LabelAt(form, step, 187, 23, 492, 25, 10.5f, FontStyle.Bold, Purple);
            LabelAt(form, removal ? "Видалити стару версію?" : "Перенести дані?", 185, 57, 494, 43, 21, FontStyle.Bold, Ink);
            LabelAt(form, removal
                ? "Знайдено попередню інсталяцію. Вона може заважати новій версії My Watch " + version + "."
                : "Обери, чи використовувати попередні налаштування, мову, моделі годинників і стан редактора.",
                188, 107, 486, 66, 12, FontStyle.Regular, Muted);
            Panel note = new Panel { Location = new Point(188, 182), Size = new Size(489, 139), BackColor = Surface };
            form.Controls.Add(note);
            LabelAt(note, removal ? "Безпечне встановлення" : hasData ? "Збережені дані знайдено" : "Збережений стан не знайдено",
                15, 13, 455, 30, 12, FontStyle.Bold, Ink);
            LabelAt(note, removal
                ? "Спочатку підготуємо нові файли й резервну копію. За твоєю згодою видалимо старі програмні файли; особисті проєкти залишаться."
                : hasData
                ? "Так — використати дані. Ні — почати з чистого стану. Перед змінами створимо перевірену резервну копію."
                : "Вибір усе одно буде збережено. Якщо доступних даних немає, новий редактор почне з чистого стану. Особисті файли не видаляються.",
                15, 49, 455, 82, 11, FontStyle.Regular, Muted);
            Button cancel = Choice(form, "CancelChoice", "Скасувати", 188, 117, Color.White, Muted, false);
            Button no = Choice(form, "NoChoice", removal ? "Ні, залишити" : "Ні, без даних", 314, 156, Color.White, Ink, false);
            Button yes = Choice(form, "YesChoice", removal ? "Так, видалити" : "Так, перенести", 479, 198, Purple, Color.White, true);
            cancel.DialogResult = DialogResult.Cancel;
            cancel.Click += delegate { answer = 12; form.Close(); };
            no.Click += delegate { answer = 11; form.Close(); };
            yes.Click += delegate { answer = 10; form.Close(); };
            form.CancelButton = cancel;
            // Do not default to removal. Enter on a focused option is an
            // intentional selection; Escape and the title-bar X cancel.
            form.Shown += delegate { no.Select(); };
            form.ShowDialog();
        }
        return answer;
    }

    static CheckBox ShortcutOption(Control parent, string name, string text, string detail, int y)
    {
        Panel card = new Panel { Location = new Point(188, y), Size = new Size(489, 70), BackColor = Surface };
        parent.Controls.Add(card);
        CheckBox option = new CheckBox { Name = name, AccessibleName = text, Text = text,
            Location = new Point(15, 8), Size = new Size(460, 28), Font = new Font("Segoe UI", 11.5f, FontStyle.Bold),
            ForeColor = Ink, BackColor = Surface, Cursor = Cursors.Hand };
        card.Controls.Add(option);
        LabelAt(card, detail, 36, 36, 435, 30, 9.5f, FontStyle.Regular, Muted);
        return option;
    }

    static int AskShortcuts(string path, bool staged, bool remove)
    {
        int answer = 12;
        using (Image logo = Logo())
        using (Form form = new Form())
        {
            form.Text = "Nova Watch — параметри встановлення";
            form.Name = "MWShortcutConsent";
            form.StartPosition = FormStartPosition.CenterScreen;
            form.FormBorderStyle = FormBorderStyle.FixedDialog;
            form.MaximizeBox = false;
            form.MinimizeBox = false;
            form.TopMost = true;
            form.Icon = Icon.ExtractAssociatedIcon(Application.ExecutablePath);
            form.AutoScaleDimensions = new SizeF(96f, 96f);
            form.AutoScaleMode = AutoScaleMode.Dpi;
            form.ClientSize = new Size(704, 548);
            form.BackColor = Color.White;
            Panel rail = new Panel { Location = new Point(0, 0), Size = new Size(160, 548), BackColor = Navy };
            rail.Paint += delegate(object sender, PaintEventArgs e) { Brand(e.Graphics, rail.ClientRectangle, logo, false); };
            form.Controls.Add(rail);
            LabelAt(form, "Параметри встановлення", 187, 23, 492, 25, 10.5f, FontStyle.Bold, Purple);
            LabelAt(form, "Де відкривати My Watch?", 185, 53, 494, 42, 20, FontStyle.Bold, Ink);
            LabelAt(form, "Обери потрібні ярлики. Можна продовжити без нових ярликів.", 188, 100, 486, 31, 11, FontStyle.Regular, Muted);
            CheckBox desktop = ShortcutOption(form, "DesktopShortcut", "Ярлик на робочому столі", "Відкривай редактор одним подвійним кліком.", 139);
            CheckBox start = ShortcutOption(form, "StartMenuShortcut", "Ярлик у меню «Пуск»", "My Watch з’явиться в списку всіх програм Windows.", 216);
            CheckBox pin = ShortcutOption(form, "PinHelp", "Показати, як закріпити в меню «Пуск»", "Закріплення плитки або на панелі завдань — через Windows.", 293);
            pin.CheckedChanged += delegate { if (pin.Checked) start.Checked = true; };
            start.CheckedChanged += delegate { if (!start.Checked) pin.Checked = false; };
            LabelAt(form, "Папка встановлення", 188, 375, 486, 24, 10.5f, FontStyle.Bold, Ink);
            Label pathLabel = LabelAt(form, path, 188, 400, 486, 37, 10, FontStyle.Regular, Muted);
            pathLabel.AutoEllipsis = true;
            using (ToolTip tip = new ToolTip())
            {
                tip.SetToolTip(pathLabel, path);
                LabelAt(form, staged ? (remove ? "Якщо стара папка залишиться зайнятою, буде використано сусідню папку з номером версії." : "Стару версію збережено за твоїм вибором: нова буде в сусідній папці.") : "Буде використано саме цю папку. Існуючі особисті файли не видаляються.", 188, 440, 486, 40, 9.5f, FontStyle.Regular, Muted);
                Button cancel = Choice(form, "CancelChoice", "Скасувати", 188, 150, Color.White, Muted, false);
                Button go = Choice(form, "InstallChoice", "Встановити", 469, 208, Purple, Color.White, true);
                cancel.Top = go.Top = 487;
                cancel.Click += delegate { form.Close(); };
                go.Click += delegate { answer = 20 + (desktop.Checked ? 1 : 0) + (start.Checked ? 2 : 0) + (pin.Checked ? 4 : 0); form.Close(); };
                form.CancelButton = cancel;
                form.Shown += delegate { desktop.Select(); };
                form.ShowDialog();
            }
        }
        return answer;
    }

    // 0: exact folder safe; 1: same/parent old folder requires staging; 2: unsafe or invalid.
    static int PathPolicy(string[] args)
    {
        try {
            string target = Path.GetFullPath(args[1]).TrimEnd('\\');
            if (target.Length <= 2 || target.StartsWith(@"\\")) return 2;
            bool same = false;
            for (int i = 2; i < args.Length; i++) {
                if (String.IsNullOrWhiteSpace(args[i])) continue;
                string old = Path.GetFullPath(args[i]).TrimEnd('\\');
                if (String.Equals(target, old, StringComparison.OrdinalIgnoreCase)) { same = true; continue; }
                if (target.StartsWith(old + @"\", StringComparison.OrdinalIgnoreCase)) return 2;
                if (old.StartsWith(target + @"\", StringComparison.OrdinalIgnoreCase)) same = true;
            }
            // Do not allow staging or relocation of protected system roots.
            foreach (Environment.SpecialFolder f in new[] { Environment.SpecialFolder.Windows, Environment.SpecialFolder.System, Environment.SpecialFolder.ProgramFiles, Environment.SpecialFolder.ProgramFilesX86, Environment.SpecialFolder.UserProfile, Environment.SpecialFolder.ApplicationData, Environment.SpecialFolder.LocalApplicationData, Environment.SpecialFolder.CommonApplicationData }) {
                string protectedPath = Environment.GetFolderPath(f).TrimEnd('\\');
                if (protectedPath.Length > 2 && (String.Equals(target, protectedPath, StringComparison.OrdinalIgnoreCase) || protectedPath.StartsWith(target + @"\", StringComparison.OrdinalIgnoreCase))) return 2;
            }
            if (same) return 1;
            if (Directory.Exists(target) && Directory.GetFileSystemEntries(target).Length > 0) return 2;
            if (File.Exists(target)) return 2;
            return 0;
        } catch { return 2; }
    }

    static int VacateEmptyFolder(string path)
    {
        try {
            string target = Path.GetFullPath(path).TrimEnd('\\');
            if (target.Length <= 2 || target.StartsWith(@"\\")) return 2;
            if (!Directory.Exists(target)) return File.Exists(target) ? 2 : 0;
            for (DirectoryInfo d = new DirectoryInfo(target); d != null; d = d.Parent)
                if ((d.Attributes & FileAttributes.ReparsePoint) != 0) return 2;
            if (Directory.GetFileSystemEntries(target).Length != 0) return 2;
            Directory.Delete(target, false);
            return 0;
        } catch { return 2; }
    }

    // Only remove a broken shortcut pointing at a verified previous My Watch
    // installation; never remove somebody else's similarly named shortcut.
    static int RemoveStaleLink(string[] args)
    {
        object shell = null, shortcut = null;
        try {
            string link = args[1];
            if (!File.Exists(link) || !String.Equals(Path.GetExtension(link), ".lnk", StringComparison.OrdinalIgnoreCase)) return 0;
            shell = Activator.CreateInstance(Type.GetTypeFromProgID("WScript.Shell"));
            shortcut = shell.GetType().InvokeMember("CreateShortcut", BindingFlags.InvokeMethod, null, shell, new object[] { link });
            string target = (string)shortcut.GetType().InvokeMember("TargetPath", BindingFlags.GetProperty, null, shortcut, null);
            if (String.IsNullOrEmpty(target) || File.Exists(target)) return 0;
            for (int i = 2; i < args.Length; i++) {
                if (String.IsNullOrWhiteSpace(args[i])) continue;
                if (String.Equals(Path.GetFullPath(target), Path.Combine(Path.GetFullPath(args[i]), "My Watch.exe"), StringComparison.OrdinalIgnoreCase)) {
                    File.Delete(link); return 0;
                }
            }
            return 0;
        } catch { return 1; }
        finally {
            if (shortcut != null && System.Runtime.InteropServices.Marshal.IsComObject(shortcut)) System.Runtime.InteropServices.Marshal.ReleaseComObject(shortcut);
            if (shell != null && System.Runtime.InteropServices.Marshal.IsComObject(shell)) System.Runtime.InteropServices.Marshal.ReleaseComObject(shell);
        }
    }

    // Process.GetProcessesByName is independent of localized tasklist output
    // and does not depend on the legacy nsProcess native plugin.
    static int CheckRunning()
    {
        try {
            Process[] processes = Process.GetProcessesByName("My Watch");
            try { return processes.Length > 0 ? 10 : 11; }
            finally { foreach (Process process in processes) process.Dispose(); }
        } catch { return 12; }
    }

    static void PinHelp()
    {
        MessageBox.Show("У меню «Пуск» знайди My Watch у списку всіх програм. Натисни правою кнопкою миші й обери «Закріпити на початковому екрані». Для панелі завдань обери «Додатково» → «Закріпити на панелі завдань», якщо цей пункт доступний.", "Nova Watch — закріплення в Windows", MessageBoxButtons.OK, MessageBoxIcon.Information);
    }

    static int AskRemains(string count)
    {
        int answer = 11;
        using (Image logo = Logo())
        using (Form form = new Form())
        {
            form.Text = "Nova Watch — перевірка залишків";
            form.StartPosition = FormStartPosition.CenterScreen;
            form.FormBorderStyle = FormBorderStyle.FixedDialog;
            form.MaximizeBox = false;
            form.MinimizeBox = false;
            form.TopMost = true;
            form.Icon = Icon.ExtractAssociatedIcon(Application.ExecutablePath);
            form.AutoScaleDimensions = new SizeF(96f, 96f);
            form.AutoScaleMode = AutoScaleMode.Dpi;
            form.ClientSize = new Size(704, 430);
            form.BackColor = Color.White;
            Panel rail = new Panel { Location = new Point(0, 0), Size = new Size(160, 430), BackColor = Navy };
            rail.Paint += delegate(object sender, PaintEventArgs e) { Brand(e.Graphics, rail.ClientRectangle, logo, false); };
            form.Controls.Add(rail);
            LabelAt(form, "Перевірка старої версії", 187, 23, 492, 25, 10.5f, FontStyle.Bold, Purple);
            LabelAt(form, "Знайдено залишки програми", 185, 57, 494, 65, 19, FontStyle.Bold, Ink);
            LabelAt(form, "Залишилося відомих програмних файлів: " + count + ". Спробувати видалити їх повторно?", 188, 130, 486, 63, 12, FontStyle.Regular, Muted);
            Panel note = new Panel { Location = new Point(188, 200), Size = new Size(489, 133), BackColor = Surface };
            form.Controls.Add(note);
            LabelAt(note, "Важливо", 15, 11, 455, 28, 12, FontStyle.Bold, Ink);
            LabelAt(note, "Залишки старої програми можуть заважати оновленню. Якщо файл зайнятий Windows, він може залишитися. Особисті проєкти та дані не видаляються.", 15, 43, 455, 82, 11, FontStyle.Regular, Muted);
            Button no = Choice(form, "KeepRemains", "Ні, залишити", 188, 224, Color.White, Ink, false);
            Button yes = Choice(form, "RemoveRemains", "Так, видалити залишки", 424, 253, Purple, Color.White, true);
            no.Click += delegate { answer = 11; form.Close(); };
            yes.Click += delegate { answer = 10; form.Close(); };
            form.CancelButton = no;
            form.Shown += delegate { no.Select(); };
            form.ShowDialog();
        }
        return answer;
    }

    static void ProgressWindow(string file, int parentId, string version)
    {
        string[] names = { "Копіювання даних у резервну папку", "Підготовка нових файлів", "Видалення старої версії", "Перевірка залишків", "Видалення залишків", "Встановлення нової версії", "Перенесення даних у програму" };
        string[] keys = { "backup", "prepare", "remove", "scan", "remains", "install", "restore" };
        using (Image logo = Logo())
        using (Form form = new Form())
        using (Timer timer = new Timer())
        {
            form.Text = "Nova Watch — встановлення";
            form.Icon = Icon.ExtractAssociatedIcon(Application.ExecutablePath);
            form.StartPosition = FormStartPosition.CenterScreen;
            form.FormBorderStyle = FormBorderStyle.FixedSingle;
            form.MaximizeBox = false;
            form.AutoScaleDimensions = new SizeF(96f, 96f);
            form.AutoScaleMode = AutoScaleMode.Dpi;
            form.ClientSize = new Size(750, 550);
            form.BackColor = Color.White;
            Panel rail = new Panel { Location = new Point(0, 0), Size = new Size(164, 550), BackColor = Navy };
            rail.Paint += delegate(object sender, PaintEventArgs e) { Brand(e.Graphics, rail.ClientRectangle, logo, false); };
            form.Controls.Add(rail);
            LabelAt(form, "МАЙСТЕР ВСТАНОВЛЕННЯ", 188, 19, 520, 20, 10, FontStyle.Bold, Purple);
            Label title = LabelAt(form, "Встановлення My Watch " + version, 185, 43, 540, 43, 19, FontStyle.Bold, Ink);
            Label summary = LabelAt(form, "Готуємо встановлення", 188, 91, 530, 24, 11, FontStyle.Regular, Muted);
            ProgressBar bar = new ProgressBar { Location = new Point(188, 120), Size = new Size(535, 10), Minimum = 0, Maximum = keys.Length, Style = ProgressBarStyle.Continuous };
            form.Controls.Add(bar);
            Label[] badges = new Label[keys.Length];
            Panel[] rows = new Panel[keys.Length];
            for (int i = 0; i < keys.Length; i++)
            {
                Panel row = new Panel { Location = new Point(188, 148 + i * 48), Size = new Size(535, 43), BackColor = Surface };
                rows[i] = row;
                form.Controls.Add(row);
                LabelAt(row, (i + 1).ToString("00"), 12, 12, 32, 24, 10, FontStyle.Bold, Purple);
                LabelAt(row, names[i], 47, 11, 336, 25, 10.5f, FontStyle.Regular, Ink);
                badges[i] = LabelAt(row, "Очікування", 382, 11, 142, 25, 10, FontStyle.Bold, Muted);
                badges[i].TextAlign = ContentAlignment.MiddleRight;
            }
            LabelAt(form, "Резервні копії: My Watch Backups • Не вимикайте комп’ютер.", 188, 510, 535, 28, 9.5f, FontStyle.Regular, Muted);
            int doneTicks = 0;
            timer.Interval = 250;
            timer.Tick += delegate {
                try {
                    using (Process p = Process.GetProcessById(parentId)) if (p.HasExited) { form.Close(); return; }
                } catch { form.Close(); return; }
                string[] states = new string[keys.Length];
                bool finished = false;
                try {
                    using (var stream = new FileStream(file, FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete))
                    using (var reader = new StreamReader(stream)) {
                        string line;
                        while ((line = reader.ReadLine()) != null) {
                            string[] parts = line.Split('|');
                            if (parts.Length != 2) continue;
                            if (parts[0] == "finish" && parts[1] == "done") finished = true;
                            int index = Array.IndexOf(keys, parts[0]);
                            if (index >= 0) states[index] = parts[1];
                        }
                    }
                } catch (IOException) { return; }
                  catch (UnauthorizedAccessException) { return; }
                int complete = 0;
                string current = null;
                for (int i = 0; i < states.Length; i++) {
                    string value = states[i] ?? "";
                    if (value == "done") { badges[i].Text = "Готово"; badges[i].ForeColor = Color.FromArgb(22, 126, 91); complete++; }
                    else if (value == "skip") { badges[i].Text = "Пропущено"; badges[i].ForeColor = Muted; complete++; }
                    else if (value == "warn") { badges[i].Text = "Залишки / увага"; badges[i].ForeColor = Color.FromArgb(166, 96, 20); complete++; }
                    else if (value == "ask") { badges[i].Text = "Потрібна згода"; badges[i].ForeColor = Purple; current = "Очікування дозволу на видалення залишків"; }
                    else if (value == "active") { badges[i].Text = "Виконується"; badges[i].ForeColor = Purple; current = names[i]; }
                    else { badges[i].Text = "Очікування"; badges[i].ForeColor = Muted; }
                    rows[i].BackColor = value == "active" || value == "ask" ? Color.FromArgb(236, 228, 255) : Surface;
                }
                bar.Value = Math.Min(complete, bar.Maximum);
                summary.Text = current ?? (complete + " із " + keys.Length + " етапів завершено або пропущено");
                if (finished) {
                    title.Text = "Встановлення завершено";
                    summary.Text = "Перевірте повідомлення майстра.";
                    if (++doneTicks >= 5) { timer.Stop(); form.Close(); }
                }
            };
            form.Shown += delegate { timer.Start(); };
            Application.Run(form);
        }
    }

    [STAThread]
    static int Main(string[] args)
    {
        try
        {
            if (args.Length == 2 && args[0] == "--art") { Art(args[1]); return 0; }
            if (args.Length == 1 && args[0] == "--running") return CheckRunning();
            if (args.Length == 2 && args[0] == "--vacate-folder") return VacateEmptyFolder(args[1]);
            if (args.Length >= 3 && args[0] == "--path-policy") return PathPolicy(args);
            if (args.Length >= 3 && args[0] == "--remove-stale-link") return RemoveStaleLink(args);
            Application.EnableVisualStyles();
            Application.SetCompatibleTextRenderingDefault(false);
            if (args.Length == 4 && args[0] == "--shortcuts") return AskShortcuts(args[1], args[2] == "yes", args[3] == "yes");
            if (args.Length == 1 && args[0] == "--pin-help") { PinHelp(); return 0; }
            if (args.Length == 2 && args[0] == "--remains") return AskRemains(args[1]);
            if (args.Length == 4 && args[0] == "--progress") { ProgressWindow(args[1], Int32.Parse(args[2]), args[3]); return 0; }
            if (args.Length != 4 || (args[0] != "remove" && args[0] != "migrate")) return 12;
            return Ask(args[0], args[1], args[2] == "1", args[3] == "1");
        }
        catch (Exception ex)
        {
            // Installer interprets this as cancelled; never assume consent.
            if (args.Length == 0 || args[0] != "--art")
                MessageBox.Show("Не вдалося відкрити майстер: " + ex.Message, "Nova Watch", MessageBoxButtons.OK, MessageBoxIcon.Error);
            return 12;
        }
    }
}
