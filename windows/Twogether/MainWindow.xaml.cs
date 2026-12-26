using System.IO;
using System.Security.Cryptography;
using System.Text.Json;
using System.Windows;
using System.Windows.Automation;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Threading;
using Twogether.Letters;

namespace Twogether;

public partial class MainWindow : Window
{
    private enum Screen { Welcome, Sealed, Example, Email, Code, Name, Pair, Enter, Today, Memories, Us, Sunday }
    private static bool LocalEnabled
    {
        get
        {
#if DEBUG
            return true;
#else
            return false;
#endif
        }
    }

    private readonly Service api = new();
    private readonly DispatcherTimer clock = new() { Interval = TimeSpan.FromSeconds(1) };
    private readonly DispatcherTimer save = new() { Interval = TimeSpan.FromMilliseconds(260) };
    private Session? session;
    private Snapshot? state;
    private Invitation? invite;
    private Draft? draft;
    private bool busy, offline, ready;
    private string name = "", email = "", query = "";
    private bool favourites;
    private readonly List<Day> memories = [];
    private string? cursor;
    private int ticks;
    private Screen screen;
    private Button? send;
    private bool dark = IsDark();

    private readonly Vault vault;

    public MainWindow() : this(Vault.Local()) { }

    internal MainWindow(Vault vault)
    {
        this.vault = vault;
        InitializeComponent();
        SetTheme(dark);
        SizeChanged += (_, _) => ArrangeNavigation();
        LocalLabel.Text = LocalEnabled ? "Local demo" : "Example";
        Loaded += async (_, _) =>
        {
            await Run(Restore);
            if (Page.Children.Count == 0) Show(Screen.Welcome);
            ready = true;
            clock.Start();
        };
        clock.Tick += async (_, _) =>
        {
            if (busy || session == null || !IsActive || capture != null) return;
            var waiting = state?.Pair is null || state.Today?.State == "waiting";
            if (++ticks >= (offline ? 7 : waiting ? 1 : 12))
            {
                ticks = 0;
                await Run(Refresh, quiet: true);
            }
        };
        save.Tick += (_, _) => Persist();
        Activated += async (_, _) => { if (ready && !busy && session != null) await Run(Refresh, quiet: true); };
        Deactivated += (_, _) =>
        {
            StopPlayback();
            if (capture != null)
            {
                CancelRecording();
                Show(Screen.Today);
                Notice("Recording cancelled when you left the window. Your text is here.");
            }
            if (ready && session != null) Persist();
        };
        Closed += (_, _) => { CancelRecording(); StopPlayback(); clock.Stop(); Persist(); api.Dispose(); };
        PreviewKeyDown += async (_, e) =>
        {
            if (busy || !Keyboard.Modifiers.HasFlag(ModifierKeys.Control)) return;
            if (e.Key is Key.OemPlus or Key.Add or Key.OemMinus or Key.Subtract)
            {
                var factor = Math.Clamp(Zoom.ScaleX + (e.Key is Key.OemPlus or Key.Add ? 0.1 : -0.1), 0.9, 1.8);
                Zoom.ScaleX = Zoom.ScaleY = factor;
                e.Handled = true;
                return;
            }
            if (state?.Pair == null) return;
            switch (e.Key)
            {
                case Key.D1: Show(Screen.Today); break;
                case Key.D2: await Run(() => History()); break;
                case Key.D3: Show(Screen.Us); break;
                case Key.R: await Run(Refresh); break;
                case Key.Enter when send is { IsEnabled: true }: await Run(Submit); break;
                default: return;
            }
            e.Handled = true;
        };
    }

    private void ArrangeNavigation() => ArrangeNavigation(ActualWidth);

    internal void ArrangeNavigation(double width)
    {
        bool compact = width is > 0 and < 760;
        DockPanel.SetDock(Rail, compact ? Dock.Top : Dock.Left);
        Rail.Width = compact ? double.NaN : 212;
        LocalLabel.VerticalAlignment = compact ? VerticalAlignment.Center : VerticalAlignment.Bottom;
        Rail.Padding = compact ? new Thickness(12, 8, 12, 6) : new Thickness(20, 24, 20, 24);
        Brand.Orientation = compact ? Orientation.Horizontal : Orientation.Vertical;
        Mark.Width = Mark.Height = compact ? 30 : 64;
        Wordmark.Margin = compact ? new Thickness(12, 0, 0, 0) : new Thickness(0, 6, 0, 32);
        DockPanel.SetDock(LocalLabel, compact ? Dock.Right : Dock.Bottom);
        Links.Columns = compact ? 3 : 1;
        LocalLabel.Visibility = compact && state?.Pair != null ? Visibility.Collapsed : Visibility.Visible;
        Brand.Visibility = compact && state?.Pair != null ? Visibility.Collapsed : Visibility.Visible;
    }

    private async Task Run(Func<Task> action, bool quiet = false)
    {
        if (busy) return;
        busy = true;
        if (!quiet)
        {
            Banner.Visibility = Visibility.Collapsed;
            Progress.Visibility = Visibility.Visible;
            Page.IsEnabled = Links.IsEnabled = false;
        }
        try { await action(); }
        catch (ServiceException error)
        {
            if (error.Code == "signed_out") Clear();
            if (error.Code == "offline") offline = true;
            if (error.Code is "day_changed" or "pair_changed" or "already_sent" or "visit_changed" or "invite_changed")
            {
                try { await Refresh(); } catch (ServiceException) { }
            }
            Notice(error.Guidance);
        }
        catch (Exception error) when (error is IOException or CryptographicException or UnauthorizedAccessException)
        {
            Notice(new ServiceException("secure_storage").Guidance);
        }
        catch (Exception) { Notice("This didn’t work. Check the local service and try again."); }
        finally
        {
            Progress.Visibility = Visibility.Hidden;
            Page.IsEnabled = Links.IsEnabled = true;
            busy = false;
        }
    }

    private void Notice(string message)
    {
        Status.Text = message;
        Banner.Visibility = Visibility.Visible;
    }

    private void Dismiss(object sender, RoutedEventArgs args) => Banner.Visibility = Visibility.Collapsed;

    internal async Task Restore()
    {
        if (!LocalEnabled) { Show(Screen.Welcome); return; }
        var saved = vault.Load();
        if (saved == null) { Show(Screen.Welcome); return; }
        session = saved.Session;
        edits.Clear();
        edits.AddRange((saved.Weekly ?? []).Where(row => row.Author == session.User.Id).Take(2));
        state = saved.OpenDay?.Validate(session);
        invite = saved.Invite is { Valid: true } ? saved.Invite : null;
        draft = saved.Draft?.Key == state?.Key ? saved.Draft : null;
        try { draft?.Clip?.Validate(); }
        catch (ServiceException) when (draft is not null)
        {
            draft = draft with { Clip = null, Pending = false };
            Notice("That recording couldn’t be restored. Check the text before sending.");
        }
        if (state != null) Show(Screen.Today);
        else
        {
            Label("Opening your notes", 28, title: true);
            ActionButton("Reconnect", Refresh, true);
            ActionButton("Sign out", SignOut);
        }
        await Refresh();
    }

    private void Persist()
    {
        save.Stop();
        if (session == null) return;
        try { vault.Save(LocalState.Capture(session, state, invite, draft, edits)); }
        catch (Exception) { Notice(new ServiceException("secure_storage").Guidance); }
    }

    private void Clear()
    {
        save.Stop();
        session = null; state = null; draft = null; invite = null;
        name = email = query = "";
        edits.Clear();
        ClearLetter();
        offline = favourites = false;
        memories.Clear();
        cursor = null;
        Show(Screen.Welcome);
        vault.Clear();
    }

    private async Task SignOut()
    {
        var old = session;
        Clear();
        if (old != null) await api.SignOut(old);
    }

    internal async Task Refresh()
    {
        if (session == null) return;
        var update = await api.State(session);
        if (offline) Banner.Visibility = Visibility.Collapsed;
        offline = false;
        if (update != state || (invite is not null && !invite.Valid))
            Apply(update, screen is Screen.Memories or Screen.Us or Screen.Enter or Screen.Sunday ? screen : null);
    }

    private void Apply(Snapshot next, Screen? destination = null)
    {
        bool newPair = state?.Pair?.Id != next.Pair?.Id;
        if (state?.Me.Language != next.Me.Language)
        {
            memories.Clear(); cursor = null;
            ClearLetter();
            if (destination == Screen.Sunday) destination = Screen.Today;
        }
        state = next;
        edits.RemoveAll(row => row.Author != next.Me.Id || row.PairId != next.Pair?.Id);
        if (newPair)
        {
            query = ""; favourites = false; memories.Clear(); cursor = null;
            ClearLetter();
            destination = null;
        }
        if (next.Key != draft?.Key || next.Today?.State != "open") draft = null;
        if (next.Pair != null || invite is not { Valid: true, Id: not null } || invite.Id != next.InvitationId)
            invite = null;
        if (next.Invite != null) invite = next.Invite;
        offline = false;
        Persist();
        if (next.Me.Name.Length == 0) Show(Screen.Name);
        else if (next.Pair == null) Show(destination is Screen.Enter or Screen.Us ? destination.Value : Screen.Pair);
        else Show(destination ?? Screen.Today);
    }

    private async Task Change(string operation, object? arguments = null, Screen? destination = null)
    {
        if (session == null) return;
        if (operation is "invite" or "cancelInvite")
            arguments = new { expected = state?.InvitationId ?? "" };
        var next = await api.State(session, operation, arguments);
        if (operation == "cancelInvite") invite = null;
        Apply(next, destination);
    }

    private void Show(Screen next)
    {
        CancelRecording();
        StopPlayback();
        screen = next;
        send = null;
        Page.Children.Clear();
        Links.Children.Clear();
        ArrangeNavigation();
        Reader.ScrollToTop();
        if (state?.Pair is not null)
        {
            foreach (var item in new[] { Screen.Today, Screen.Memories, Screen.Us })
            {
                var link = ActionButton(item.ToString(), () => item == Screen.Memories ?
                    History() : Navigate(item), false, Links);
                link.HorizontalContentAlignment = HorizontalAlignment.Left;
                if (screen == item || (item == Screen.Memories && screen == Screen.Sunday)) link.Background = Ink("Blush");
            }
            ActionButton("Refresh", Refresh, false, Links);
        }
        if (next is Screen.Welcome or Screen.Sealed or Screen.Example) Intro();
        else if (next is Screen.Email or Screen.Code or Screen.Name) SignIn();
        else if (next is Screen.Pair or Screen.Enter) Pairing();
        else if (next == Screen.Today) Today();
        else if (next == Screen.Memories) Archive();
        else if (next == Screen.Sunday) LetterEditor();
        else if (next == Screen.Us) Us();
    }

    private Task Navigate(Screen next) { Show(next); return Task.CompletedTask; }

    private void Intro()
    {
        const string question = "What ordinary thing do you miss doing side by side?";
        if (screen == Screen.Welcome)
        {
            Eyebrow("1 of 3  /  A daily letter");
            Label("A little closer, one question at a time.", 38, title: true);
            Label("Leave a note for the person you miss. Your answers open together when you’re both ready.");
            NoteCard("Example question", question);
            ActionButton("Show me how", () => Navigate(Screen.Sealed), true);
            if (LocalEnabled) ActionButton("I already have an account", () => Navigate(Screen.Email));
            return;
        }
        var locked = screen == Screen.Sealed;
        Eyebrow(locked ? "2 of 3  /  Example" : "3 of 3  /  Example");
        Label(question, 31, title: true);
        NoteCard("You", "Picking a loaf at the bakery. You always find the one with the crispiest crust.");
        if (locked)
        {
            Label("Milo’s note is sealed. You both get to answer first.", color: "Teal");
            ActionButton("Open both notes", () => Navigate(Screen.Example), true);
        }
        else
        {
            NoteCard("Milo", "The walk home with a warm loaf between us. We never make it back with both ends.", true);
            Label("This example won’t appear in Memories.", 15, "Muted");
            if (LocalEnabled && session == null) ActionButton("Get started", () => Navigate(Screen.Email), true);
        }
        ActionButton("Back", () => Navigate(session != null ? Screen.Pair : locked ? Screen.Welcome : Screen.Sealed));
    }

    private void SignIn()
    {
        Eyebrow("Local demo");
        if (screen == Screen.Code)
        {
            Label("Check your inbox", 33, title: true);
            Label("Enter the six digits sent to " + email + " in the local demo inbox.");
            var field = new PasswordBox { MaxLength = 6, MinHeight = 44, Padding = new Thickness(12) };
            AutomationProperties.SetName(field, "Email code");
            Page.Children.Add(field);
            ActionButton("Continue", async () =>
            {
                session = await api.Verify(email, field.Password);
                field.Clear();
                email = "";
                Persist();
                Page.Children.Clear();
                Label("Opening your notes", 28, title: true);
                ActionButton("Reconnect", Refresh, true);
                ActionButton("Sign out", SignOut);
                var initial = await api.State(session);
                if (initial.Me.Name == "" && name != "")
                    Apply(await api.State(session, "profile", new { name, zone = Contract.TimeZoneName() }));
                else Apply(initial);
            }, true);
            ActionButton("Send another code", async () => { field.Clear(); await api.RequestCode(email); });
            ActionButton("Change email", () => Navigate(Screen.Email));
            return;
        }
        Label("What can we call you?", 33, title: true);
        var first = Field("First name", name);
        if (screen == Screen.Name)
        {
            ActionButton("Save name", () => Change("profile", new { name = first.Text, zone = Contract.TimeZoneName() }), true);
            ActionButton("Sign out", SignOut);
            return;
        }
        var address = Field("Email", email);
        Label("Use an address like fern@example.test. A new code lets you sign in on another device or recover access.", 15, "Muted");
        ActionButton("Send code", async () =>
        {
            email = address.Text.Trim().ToLowerInvariant();
            name = first.Text.Trim();
            await api.RequestCode(email);
            Show(Screen.Code);
        }, true);
        ActionButton("Back", () => Navigate(Screen.Welcome));
    }

    private void Pairing()
    {
        Eyebrow("A place for two");
        Label("Welcome, " + state!.Me.Name + ".", 34, title: true);
        if (screen == Screen.Enter)
        {
            var input = Field("Your partner’s invitation code");
            ActionButton("Pair with my partner", () => Change("join", new { code = input.Text }), true);
            ActionButton("Back", () => Navigate(Screen.Pair));
        }
        else
        {
            if (invite is { Valid: true } active)
            {
                Label("Waiting for your partner", color: "Teal");
                var display = Field("Single-use code", active.Code);
                display.IsReadOnly = true;
                display.FontSize = 25;
                Label("Share this privately by " + active.Expires.LocalDateTime.ToString("g") + ".", 15, "Muted");
                ActionButton("Copy invitation code", () =>
                {
                    if (active.Valid && active == invite)
                    {
                        Clipboard.SetText(active.Code);
                        Notice("Copied. Share this code only with your partner.");
                    }
                    return Task.CompletedTask;
                });
                ActionButton("Cancel invitation", () => Change("cancelInvite"));
            }
            else if (state.InvitationId != null)
            {
                Label("You have a code on another device. Replacing it here will make the old code stop working.");
                ActionButton("Replace previous code", () => Change("invite"), true);
                ActionButton("Cancel invitation", () => Change("cancelInvite"));
            }
            else
            {
                Label("Your invitation works once and expires in 24 hours.");
                ActionButton("Create an invitation", () => Change("invite"), true);
            }
            ActionButton("Enter a partner’s code", () => Navigate(Screen.Enter));
            ActionButton("Explore an example", () => Navigate(Screen.Example));
            ActionButton("My account", () => Navigate(Screen.Us));
        }
        ActionButton("Sign out", SignOut);
    }
}
