using System.Globalization;
using System.Windows.Automation;
using System.Windows.Controls;
using Twogether.Letters;

namespace Twogether;

public partial class MainWindow
{
    private void VisitOptions(Pair pair, Day day)
    {
        var today = DateOnly.ParseExact(day.Id, "yyyy-MM-dd", CultureInfo.InvariantCulture);
        var expected = pair.Visit?.ToString("yyyy-MM-dd", CultureInfo.InvariantCulture) ?? "";
        var selected = pair.Visit is { } date && date >= today ? date : today;
        Eyebrow("Our next visit");
        if (pair.Visit is { } visit)
        {
            int days = visit.DayNumber - today.DayNumber;
            Label(days switch
            {
                < 0 => "That date has passed",
                0 => "Today",
                1 => "One more sleep",
                _ => $"{days} days to go"
            }, 26, title: true);
            Label(visit.ToString("D"));
        }
        Label("Both of you will see this date in your shared calendar.", 15, "Muted");
        var calendar = new DatePicker
        {
            DisplayDateStart = today.ToDateTime(TimeOnly.MinValue),
            SelectedDate = selected.ToDateTime(TimeOnly.MinValue),
            DisplayDate = selected.ToDateTime(TimeOnly.MinValue),
            MinHeight = 44
        };
        AutomationProperties.SetName(calendar, "Visit date");
        Page.Children.Add(calendar);
        async Task Save(string value)
        {
            if (pair.Id != state?.Pair?.Id) throw new ServiceException("pair_changed");
            await Change("visit", new { pair = pair.Id, visit = value, expected }, Screen.Us);
        }
        ActionButton("Save for both", async () =>
        {
            if (calendar.SelectedDate is not { } choice) { Notice("Choose a visit date first."); return; }
            if (Confirm("Show " + choice.ToString("D") + " to both of you?"))
                await Save(choice.ToString("yyyy-MM-dd", CultureInfo.InvariantCulture));
        });
        if (pair.Visit != null)
            ActionButton("Remove date", async () =>
            {
                if (Confirm("Remove the date from both calendars?")) await Save("");
            });
    }
}
