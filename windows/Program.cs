using System;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.IO;
using System.Reflection;
using System.Windows.Forms;
using Microsoft.Web.WebView2.Core;
using Microsoft.Web.WebView2.WinForms;

namespace UMBRA
{
    internal static class Program
    {
        [STAThread]
        static void Main()
        {
            ApplicationConfiguration.Initialize();
            Application.Run(new GameForm());
        }
    }

    public class GameForm : Form
    {
        private readonly WebView2 webView;

        public GameForm()
        {
            Text = "UMBRA";
            BackColor = Color.FromArgb(5, 5, 6);
            Width = 1280;
            Height = 720;
            MinimumSize = new Size(800, 500);
            StartPosition = FormStartPosition.CenterScreen;
            KeyPreview = true;
            Icon = CreateAppIcon();

            webView = new WebView2
            {
                Dock = DockStyle.Fill,
                DefaultBackgroundColor = Color.FromArgb(5, 5, 6)
            };
            Controls.Add(webView);

            Load += async (_, _) =>
            {
                string appDataDir = Path.Combine(
                    Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
                    "UMBRA"
                );
                string userDataDir = Path.Combine(appDataDir, "WebView2");
                string wwwDir = Path.Combine(appDataDir, "www");
                Directory.CreateDirectory(userDataDir);
                Directory.CreateDirectory(wwwDir);

                string htmlOut = Path.Combine(wwwDir, "index.html");
                using (Stream? res = Assembly.GetExecutingAssembly().GetManifestResourceStream("index.html"))
                {
                    if (res != null)
                    {
                        using FileStream fs = File.Create(htmlOut);
                        await res.CopyToAsync(fs);
                    }
                }

                var env = await CoreWebView2Environment.CreateAsync(null, userDataDir);
                await webView.EnsureCoreWebView2Async(env);

                var settings = webView.CoreWebView2.Settings;
                settings.AreDefaultContextMenusEnabled = false;
                settings.AreDevToolsEnabled = false;
                settings.IsStatusBarEnabled = false;
                settings.IsZoomControlEnabled = false;

                webView.CoreWebView2.SetVirtualHostNameToFolderMapping(
                    "umbra.local",
                    wwwDir,
                    CoreWebView2HostResourceAccessKind.Allow
                );

                webView.CoreWebView2.Navigate("https://umbra.local/index.html");
            };
        }

        protected override void OnKeyDown(KeyEventArgs e)
        {
            if (e.KeyCode == Keys.F11)
            {
                if (FormBorderStyle == FormBorderStyle.None)
                {
                    FormBorderStyle = FormBorderStyle.Sizable;
                    WindowState = FormWindowState.Normal;
                }
                else
                {
                    FormBorderStyle = FormBorderStyle.None;
                    WindowState = FormWindowState.Maximized;
                }
                e.Handled = true;
            }
            base.OnKeyDown(e);
        }

        private static Icon CreateAppIcon()
        {
            using var bmp = new Bitmap(64, 64);
            using var g = Graphics.FromImage(bmp);
            g.SmoothingMode = SmoothingMode.AntiAlias;
            g.Clear(Color.FromArgb(5, 5, 6));
            g.FillEllipse(Brushes.Black, 10, 10, 44, 44);
            using var pen = new Pen(Color.FromArgb(220, 220, 225), 2.5f);
            g.DrawEllipse(pen, 10, 10, 44, 44);
            g.FillEllipse(Brushes.White, 22, 28, 6, 8);
            g.FillEllipse(Brushes.White, 36, 28, 6, 8);
            return Icon.FromHandle(bmp.GetHicon());
        }
    }
}
