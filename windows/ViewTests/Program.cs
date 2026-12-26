using System.IO;
using System.Text.Json;
using System.Windows;
using System.Windows.Automation;
using System.Windows.Controls;
using System.Windows.Documents;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using System.Windows.Threading;
using Twogether;
using Twogether.Letters;

internal static class Program
{
    [STAThread]
    private static int Main()
    {
#if DEBUG
        if (Environment.GetEnvironmentVariable("TW_BRIDGE") is not { } folder ||
            Environment.GetEnvironmentVariable("TW_WPF_JOURNEY") != "1")
        {
            Console.Error.WriteLine("Run through the isolated Windows test driver.");
            return 2;
        }
        Application.ResourceAssembly = typeof(MainWindow).Assembly;
        var application = new Application { ShutdownMode = ShutdownMode.OnExplicitShutdown };
        application.Resources = new ResourceDictionary
        {
            Source = new Uri("pack://application:,,,/Twogether;component/Resources.xaml")
        };
        var dispatcher = Dispatcher.CurrentDispatcher;
        SynchronizationContext.SetSynchronizationContext(new DispatcherSynchronizationContext(dispatcher));
        var frame = new DispatcherFrame();
        var outcome = 1;
        dispatcher.InvokeAsync(async () =>
        {
            try
            {
                await Exercise(folder);
                Console.WriteLine("Offscreen WPF control journey and protected state passed.");
                outcome = 0;
            }
            catch (Exception error)
            {
                // No input, mail, session, answers or paths in failures.
                Console.Error.WriteLine("WPF test stopped (" + error.GetType().Name + ").");
            }
            finally { frame.Continue = false; }
        });
        Dispatcher.PushFrame(frame);
        return outcome;
#else
        return 2;
#endif
    }

#if DEBUG
    private static void Check(bool condition)
    {
        if (!condition) throw new InvalidOperationException();
    }

    private static async Task Exercise(string folder)
    {
        var privateState = Directory.CreateTempSubdirectory("twogether-presentation-");
        var vault = new Vault(privateState.FullName);
        var window = new MainWindow(vault);
        var root = (DockPanel)window.Content;
        window.Content = null;
        root.SetResourceReference(Panel.BackgroundProperty, "Paper");
        TextElement.SetFontFamily(root, window.FontFamily);
        TextElement.SetFontSize(root, window.FontSize);
        var shots = Environment.GetEnvironmentVariable("TW_WPF_EVIDENCE");
        if (shots != null) Directory.CreateDirectory(shots);

        IEnumerable<Button> Controls() => window.Page.Children.OfType<Button>()
            .Concat(window.Links.Children.OfType<Button>());

        async Task Tap(string label)
        {
            var button = Controls().Single(b => Equals(b.Content, label));
            Check(button.IsEnabled);
            button.RaiseEvent(new RoutedEventArgs(Button.ClickEvent, button));
            for (var i = 0; i < 500 && !window.Page.IsEnabled; i++) await Task.Delay(20);
            Check(window.Page.IsEnabled && window.Banner.Visibility != Visibility.Visible);
        }

        void Type(string label, string text) =>
            window.Page.Children.OfType<TextBox>().Single(t => AutomationProperties.GetName(t) == label).Text = text;

        void Capture(string name, int width = 1000, double scale = 1)
        {
            Check(!window.IsVisible && !window.IsActive);
            window.ArrangeNavigation(width);
            window.Zoom.ScaleX = window.Zoom.ScaleY = scale;
            root.Measure(new Size(width, 780));
            root.Arrange(new Rect(0, 0, width, 780));
            root.UpdateLayout();
            Check(window.Page.ActualWidth > 0 && window.Links.Columns == (width < 760 ? 3 : 1));
            var bitmap = new RenderTargetBitmap(width, 780, 96, 96, PixelFormats.Pbgra32);
            bitmap.Render(root);
            if (shots == null) return;
            var image = new PngBitmapEncoder();
            image.Frames.Add(BitmapFrame.Create(bitmap));
            using var output = new FileStream(Path.Combine(shots, name + ".png"), FileMode.CreateNew, FileAccess.Write);
            image.Save(output);
        }

        async Task<string> Code(string address)
        {
            using var mail = JsonDocument.Parse(await File.ReadAllTextAsync(Path.Combine(folder, address)));
            return mail.RootElement.GetProperty("token").GetString()!;
        }

        try
        {
            await window.Restore();
            Capture("welcome");
            await Tap("Show me how");
            await Tap("Open both notes");
            await Tap("Get started");
            const string writer = "sky@example.test", partner = "wren@example.test";
            Type("First name", "Sky");
            Type("Email", writer);
            await Tap("Send code");
            window.Page.Children.OfType<PasswordBox>().Single().Password = await Code(writer);
            await Tap("Continue");
            Check(vault.Load()?.Session.User.Id.Length > 0);
            using var client = new Service();
            await client.RequestCode(partner);
            var recipient = await client.Verify(partner, await Code(partner));
            await client.State(recipient, "profile", new { name = "Wren", zone = "Australia/Brisbane" });
            var invite = (await client.State(recipient, "invite", new { expected = "" })).Invite!;
            await Tap("Enter a partner’s code");
            Type("Your partner’s invitation code", invite.Code);
            await Tap("Pair with my partner");
            Capture("today");
            Capture("today-large", 590, 1.5);
            const string reply = "A seat by the open window";
            Type("Your answer", reply);
            for (int i = 0; i < 50 && vault.Load()?.Draft?.Text != reply; i++) await Task.Delay(30);
            Check(vault.Load()?.Draft?.Text == reply);
            var ciphertext = await File.ReadAllBytesAsync(Directory.GetFiles(privateState.FullName).Single());
            Check(ciphertext.AsSpan().IndexOf(System.Text.Encoding.UTF8.GetBytes(reply)) < 0);
            await Tap("Send my note");
            Capture("sealed");
            Check(vault.Load()?.Draft == null && vault.Load()?.OpenDay == null);
            var open = await client.State(recipient);
            Check(open.Today?.Theirs == null && open.Today?.State == "open");
            var args = open.Key!.Arguments();
            args["text"] = "A cup of cinnamon tea";
            var result = await client.State(recipient, "answer", args);
            Check(result.Today?.Theirs?.Text == reply);
            await window.Refresh();
            Capture("reveal");
            await Tap("Favourite");
            await Tap("Memories");
            Check(Controls().Any(b => Equals(b.Content, "Remove favourite")));
            Capture("memories");
            await Tap("Our Sunday Letter");
            Type("A letter in your words", "The morning ferry");
            for (int i = 0; i < 50 && vault.Load()?.Weekly?.Length != 1; i++) await Task.Delay(30);
            Check(vault.Load()?.Weekly?.Single().Text == "The morning ferry");
            await Tap("Last week");
            await Tap("This week");
            Check(window.Page.Children.OfType<TextBox>().Any(t => t.Text == "The morning ferry"));
            await Tap("Review for sharing");
            Capture("review");
            await Tap("Back to memories");
            await Tap("Us");
            await Tap(Controls().Any(b => Equals(b.Content, "Use dark appearance"))
                ? "Use dark appearance" : "Use light appearance");
            await Tap("Today");
            Capture("reveal-alternate");
            await client.State(recipient, "unpair", new { pair = open.Pair!.Id, confirm = recipient.User.Id });
            await window.Refresh();
            Check(!Controls().Any(b => Equals(b.Content, "Memories")));
            Check(vault.Load()?.Weekly?.Length == 0);
            await Tap("Sign out");
            Check(vault.Load() == null && !window.IsVisible);
            await client.SignOut(recipient);
        }
        finally
        {
            window.Close();
            vault.Clear();
            privateState.Delete();
        }
    }
#endif
}
