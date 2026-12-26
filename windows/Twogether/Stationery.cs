using System.Windows;
using System.Windows.Automation;
using System.Windows.Controls;
using System.Windows.Media;
using Microsoft.Win32;

namespace Twogether;

public partial class MainWindow
{
    private static Brush Ink(string role) => (Brush)Application.Current.FindResource(role);

    private static bool IsDark()
    {
        if (SystemParameters.HighContrast) return SystemColors.WindowColor.R < 128;
        var setting = Registry.GetValue(
            @"HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize",
            "AppsUseLightTheme", 1);
        return setting is 0;
    }

    private static void SetTheme(bool dark)
    {
        (string Role, string Light, string Night)[] swatches =
        [
            ("Paper", "#FFF8F3", "#191419"), ("Sheet", "#FFFFFF", "#271F27"),
            ("Ink", "#281B25", "#FFF5F1"), ("Muted", "#725C68", "#D0B6C3"),
            ("Berry", "#AD2851", "#FF9BB3"), ("OnBerry", "#FFFFFF", "#281B25"),
            ("Teal", "#246B62", "#84D6C4"), ("Seam", "#E9D8D6", "#4B3944"),
            ("Blush", "#F9DFE5", "#4B2938"), ("Danger", "#A42830", "#FFA9AB")
        ];
        foreach (var (role, light, night) in swatches)
        {
            var resource = (Brush)new BrushConverter().ConvertFromString(dark ? night : light)!;
            if (SystemParameters.HighContrast)
                resource = role switch
                {
                    "Paper" or "Sheet" or "Blush" or "OnBerry" => SystemColors.WindowBrush,
                    _ => SystemColors.WindowTextBrush
                };
            Application.Current.Resources[role] = resource;
        }
    }

    private TextBlock Label(string text, double size = 17, string color = "Ink", bool title = false)
    {
        var block = new TextBlock
        {
            Text = text, TextWrapping = TextWrapping.Wrap, FontSize = size, Foreground = Ink(color),
            FontFamily = title ? new FontFamily("Georgia") : FontFamily,
            FontWeight = title ? FontWeights.SemiBold : FontWeights.Normal,
            Margin = new Thickness(0, 2, 0, title ? 19 : 12)
        };
        if (title) AutomationProperties.SetHeadingLevel(block, AutomationHeadingLevel.Level1);
        Page.Children.Add(block);
        return block;
    }

    private void Eyebrow(string text) => Label(text.ToUpperInvariant(), 14, "Berry").FontWeight = FontWeights.Bold;

    private TextBox Field(string label, string value = "", bool multiline = false)
    {
        Label(label, 15, "Muted");
        var field = new TextBox
        {
            Text = value, AcceptsReturn = multiline, TextWrapping = multiline ? TextWrapping.Wrap : TextWrapping.NoWrap,
            MinHeight = multiline ? 130 : 44, MaxHeight = multiline ? 320 : 90,
            VerticalScrollBarVisibility = multiline ? ScrollBarVisibility.Auto : ScrollBarVisibility.Hidden,
            IsUndoEnabled = false
        };
        AutomationProperties.SetName(field, label);
        Page.Children.Add(field);
        return field;
    }

    private Button ActionButton(string title, Func<Task> action, bool primary = false, Panel? host = null)
    {
        var button = new Button { Content = title };
        AutomationProperties.SetName(button, title);
        if (primary)
        {
            button.Background = Ink("Berry");
            button.Foreground = Ink("OnBerry");
            button.BorderBrush = Ink("Berry");
        }
        button.Click += async (_, _) => await Run(action);
        (host ?? Page).Children.Add(button);
        return button;
    }

    private void NoteCard(string name, string text, bool partner = false, string? reaction = null)
    {
        var notes = new StackPanel();
        notes.Children.Add(new TextBlock
        {
            Text = name, TextWrapping = TextWrapping.Wrap, FontWeight = FontWeights.SemiBold, Foreground = Ink(partner ? "Teal" : "Berry"),
            Margin = new Thickness(0, 0, 0, 8)
        });
        notes.Children.Add(new TextBlock { Text = text, TextWrapping = TextWrapping.Wrap });
        if (reaction != null)
            notes.Children.Add(new TextBlock
            {
                Text = reaction switch { "heart" => "Loved", "smile" => "Made me smile", _ => "Let’s talk" },
                Foreground = Ink("Muted"), Margin = new Thickness(0, 10, 0, 0)
            });
        Page.Children.Add(new Border
        {
            Child = notes, Background = Ink("Sheet"), BorderBrush = Ink("Seam"),
            BorderThickness = new Thickness(1), CornerRadius = new CornerRadius(18),
            Padding = new Thickness(20), Margin = new Thickness(0, 0, 0, 16)
        });
    }
}
