"""GTK screens. All service calls are serialized off the UI thread by the app."""
from datetime import date
from zoneinfo import ZoneInfo, ZoneInfoNotFoundError

from letters import Trouble, arguments, decode_audio, compose_week, local_time, local_zone, unlocked, write_export
from stationery import Gdk, Gtk, action, box, entry, label, mark, note


def title(text):
    return label(text, "title")


def caption(text):
    return label(text, "eyebrow")


def hint(text):
    return label(text, "hint")


def primary(text, callback):
    return action(text, callback, "primary")


class Pages:
    def compose(self, body):
        page = self.active_page
        if page == "welcome":
            body.append(mark(84))
            body.append(caption("1 OF 3   /   A DAILY LETTER"))
            body.append(title("A little closer, one question at a time."))
            body.append(label("Leave a note for the person you miss. Your answers open together, whenever you’re both ready."))
            panel = box(style="sheet")
            panel.append(caption("EXAMPLE QUESTION"))
            panel.append(label("What ordinary thing do you miss doing side by side?", "question"))
            body.append(panel)
            body.append(primary("Show me how", lambda: self.navigate("sealed")))
            body.append(action("I already have an account", lambda: self.navigate("email")))
        elif page in ("sealed", "example", "preview"):
            sealed = page == "sealed"
            body.append(caption("2 OF 3   /   EXAMPLE" if sealed else "EXAMPLE" if page == "preview" else "3 OF 3   /   EXAMPLE"))
            body.append(title("What ordinary thing do you miss doing side by side?"))
            body.append(note("You", dict(text="Picking a loaf at the bakery. You always find the one with the crispiest crust.")))
            if sealed:
                body.append(note("Milo’s note is sealed", dict(text="You both get to answer before either of you can read the other’s note."), True))
                body.append(primary("Open both notes", lambda: self.navigate("example")))
                body.append(action("Back", lambda: self.navigate("welcome")))
            else:
                body.append(note("Milo", dict(text="The walk home with a warm loaf between us. We never make it back with both ends."), True))
                body.append(hint("This example won’t be saved to Memories."))
                if self.book.session:
                    body.append(primary("Back to pairing", lambda: self.navigate("pair")))
                else:
                    body.append(primary("Get started", lambda: self.navigate("email")))
                    body.append(action("Back", lambda: self.navigate("sealed")))
        elif page in ("email", "code", "profile", "reconnect"):
            self.account(body)
        elif page in ("pair", "join"):
            self.pairing(body)
        elif page == "today":
            self.today(body)
        elif page == "memories":
            self.archive(body)
        elif page == "visit":
            self.visit_picker(body)
        elif page == "sunday":
            self.letter(body)
        elif page in ("us", "account"):
            self.us(body)

    def account(self, body):
        body.append(mark())
        body.append(caption("LOCAL DEMO"))
        if self.active_page == "email":
            body.append(title("What can we call you?"))
            body.append(label("Your email code is also your way back on another device. Use a synthetic address ending in @example.test."))
            row, name = entry("First name", self.name)
            body.append(row)
            row, email = entry("Email", self.email)
            email.set_input_purpose(Gtk.InputPurpose.EMAIL)
            body.append(row)
            send = lambda: self.request_mail(email.get_text(), name.get_text())
            email.connect("activate", lambda *_: send())
            body.append(primary("Send code", send))
            body.append(action("Back", lambda: self.navigate("welcome")))
        elif self.active_page == "code":
            body.append(title("Check the local inbox"))
            body.append(label("Enter the six digits sent to " + self.email + ". Your code lasts ten minutes."))
            row, token = entry("Email code", secret=True)
            token.set_max_length(6)
            token.connect("activate", lambda *_: self.verify(token.get_text()))
            body.append(row)
            body.append(primary("Continue", lambda: self.verify(token.get_text())))
            body.append(action("Send another code", lambda: self.request_mail(self.email, self.name)))
            body.append(action("Change email", lambda: self.navigate("email")))
        elif self.active_page == "profile":
            body.append(title("A name for your notes"))
            row, name = entry("First name", self.name)
            body.append(row)
            body.append(primary("Save name", lambda: self.change("profile", name=name.get_text(), zone=local_zone())))
            body.append(action("Sign out", self.sign_out))
        else:
            body.append(title("Let’s reconnect"))
            body.append(primary("Try again", self.refresh))
            body.append(action("Sign out", self.sign_out))

    def pairing(self, body):
        body.append(mark(76))
        body.append(caption("A PLACE FOR TWO"))
        body.append(title("Welcome, " + self.book.state["me"]["name"] + "."))
        if self.active_page == "join":
            row, field = entry("Invitation code")
            join = lambda: self.change("join", code=field.get_text().strip())
            field.connect("activate", lambda *_: join())
            body.append(row)
            body.append(primary("Pair with my partner", join))
            body.append(action("Back", lambda: self.navigate("pair")))
        else:
            if self.book.invite:
                panel = box(style="sheet")
                panel.append(label("Waiting for your partner", "companion"))
                panel.append(label(self.book.invite["code"], "code"))
                expiry = local_time(self.book.invite["expires"]).strftime("%d %B at %H:%M")
                panel.append(hint("Use once by " + expiry + "."))
                panel.append(primary("Copy invitation code", self.copy_invite))
                body.append(panel)
                body.append(action("Cancel invitation", lambda: self.change("cancelInvite")))
            elif self.book.state.get("invitationId"):
                body.append(label("You have a code on another device. Replacing it here will make the old code stop working."))
                body.append(primary("Replace previous code", lambda: self.change("invite")))
                body.append(action("Cancel invitation", lambda: self.change("cancelInvite")))
            else:
                body.append(label("Invite the one person you’d like to trade notes with. Your code works once and expires after a day."))
                body.append(primary("Create an invitation", lambda: self.change("invite")))
            body.append(action("Enter a partner’s code", lambda: self.navigate("join")))
            body.append(hint("Your shared day resets at midnight in the inviter’s time zone."))
            body.append(action("Explore an example", lambda: self.navigate("preview")))
            body.append(action("My account", lambda: self.navigate("account")))
        body.append(action("Sign out", self.sign_out))

    def copy_invite(self):
        if self.book.invite:
            Gdk.Display.get_default().get_clipboard().set(self.book.invite["code"])
            self.notice("Copied. Share this code only with your partner.")

    def today(self, body):
        pair = self.book.state["pair"]
        day = self.book.state["today"]
        body.append(caption("BOTH NOTES ARE OPEN" if unlocked(day) else "A NOTE FOR " + pair["partner"].upper()))
        body.append(hint(date.fromisoformat(day["id"]).strftime("%A %d %B")))
        body.append(title(day["question"]))
        if day["state"] == "open":
            self.composer(body, day)
        elif day["state"] == "waiting":
            body.append(note("You", day["mine"]))
            body.append(label("Sent and sealed", "companion"))
            body.append(label("Your notes will open together after " + pair["partner"] + " answers. You can come back later."))
        elif unlocked(day):
            self.reveal(body, day)
        else:
            body.append(hint("You both took today off. Tomorrow brings a new question."))
        clock = local_time(day["reset"]).strftime("%d %B at %H:%M")
        body.append(hint(f"Next question {clock} here. Midnight in {pair['zone']}."))

    def composer(self, body, day):
        data = self.book.draft or {}
        panel = box(style="sheet", gap=10)
        panel.append(label("Your note", "label"))
        text = Gtk.TextView(wrap_mode=Gtk.WrapMode.WORD_CHAR, accepts_tab=False)
        text.update_property([Gtk.AccessibleProperty.LABEL], ["Your answer"])
        text.add_css_class("composer")
        scroll = Gtk.ScrolledWindow(min_content_height=126)
        scroll.set_child(text)
        panel.append(scroll)
        info = hint("")
        panel.append(info)
        body.append(panel)
        send = primary("Retry sending" if data.get("pending") else "Send my note", self.send)
        voice = box(gap=6)
        body.append(voice)
        body.append(send)
        buffer = text.get_buffer()
        buffer.set_text(data.get("text", ""))

        def update(initial=False):
            value = buffer.get_text(*buffer.get_bounds(), True)
            if not initial:
                self.book.edit(value)
                self.save_later()
                send.set_label("Send my note")
            status = "Pending" if initial and data.get("pending") else "Private until you both answer"
            info.set_text(f"{status}   ·   {len(value):,} / 1,500")
            send.set_sensitive(bool(value.strip() or data.get("clip")) and len(value) <= 1500)

        update(True)
        buffer.connect("changed", lambda *_: update())
        if day["skipRequested"]:
            body.append(hint("You offered to skip. The day stays open unless you both agree."))
        elif day["partnerSkip"]:
            body.append(hint("Your partner offered a day off. Agree to skip, or send your own answer."))
        skip_label = ("Withdraw skip request" if day["skipRequested"]
                      else "Agree to skip today" if day["partnerSkip"] else "Suggest skipping today")
        args = arguments(self.book.state)
        skip = action(skip_label, lambda: self.change("skip", **args, enabled=not day["skipRequested"]))
        body.append(skip)
        self.voice_composer(voice, send, skip, data.get("clip"))

    def voice_composer(self, row, send, skip, clip):
        recorder = self.recorder
        controls = box(horizontal=True, gap=8)
        status = label("Opening microphone…", "companion")
        status.set_visible(False)
        controls.set_visible(False)
        row.append(status)
        row.append(controls)
        stop = action("Stop recording", recorder.stop)
        stop.set_sensitive(False)
        controls.append(stop)
        controls.append(action("Cancel recording", self.render))

        def finished(result):
            try:
                if result is not None:
                    self.book.attach(*result)
                    self.save()
                    self.notice()
                else:
                    self.notice(str(Trouble("microphone")))
            except Trouble as error:
                self.notice(str(error))
            self.render()

        def progress(message):
            status.set_text(message)
            stop.set_sensitive(recorder.elapsed >= 1 and not recorder.finishing)

        def begin():
            if self.busy or recorder.active:
                return
            self.stop_playback()
            try:
                recorder.start(progress, finished)
            except Trouble as error:
                self.notice(str(error))
                return
            self.notice()
            start.set_visible(False)
            if clip:
                preview.set_visible(False)
                discard.set_visible(False)
            for button in (send, skip):
                button.set_visible(False)
            controls.set_visible(True)
            status.set_visible(True)

        if clip:
            preview_label = f"Preview recording · 0:{clip['seconds']:02d}"

            def listen():
                stopping = self.playing and self.playing[0] is preview
                self.stop_playback()
                if stopping:
                    return
                def ended(failed):
                    self.stop_playback()
                    if failed:
                        self.notice(str(Trouble("audio")))
                try:
                    self.player.start(decode_audio(clip["encoded"]), ended)
                    self.playing = (preview, preview_label)
                    preview.set_label("Stop preview")
                except Trouble as error:
                    self.notice(str(error))

            def remove():
                self.book.attach(None)
                self.save()
                self.render()

            preview = action(preview_label, listen)
            discard = action("Discard recording", remove)
            row.append(preview)
            secondary = box(horizontal=True, gap=6)
            secondary.set_halign(Gtk.Align.CENTER)
            secondary.append(discard)
            row.append(secondary)
        start = action("Record again" if clip else "Record a voice note · 45 sec", begin)
        (secondary if clip else row).append(start)

    def reveal(self, body, day):
        if not unlocked(day):
            return
        pair = self.book.state["pair"]
        args = dict(pair=pair["id"], day=day["id"])
        body.append(note(pair["partner"], day["theirs"], True))
        if day["theirs"].get("voice"):
            self.play_button(body, day, "theirs", "Play " + pair["partner"] + "’s voice note")
        body.append(note("You", day["mine"]))
        if day["mine"].get("voice"):
            self.play_button(body, day, "mine", "Play your voice note")
        controls = box(horizontal=True, gap=8)
        controls.append(action("Favourited" if day["favourite"] else "Favourite",
                               lambda: self.change("favourite", **args, enabled=not day["favourite"])))
        loved = day["theirs"].get("reaction") == "heart"
        controls.append(action("Remove heart" if loved else "Love this",
                               lambda: self.change("react", **args, reaction="" if loved else "heart")))
        body.append(controls)

    def stop_playback(self):
        self.play_id += 1
        self.player.stop()
        if self.playing:
            button, original = self.playing
            self.playing = None
            button.set_label(original)

    def play_button(self, body, day, speaker, original):
        account = self.book.session
        pair = self.book.state["pair"]["id"]
        def clicked():
            stopping = self.playing and self.playing[0] is button
            self.stop_playback()
            if stopping:
                return
            ticket = self.play_id
            def ended(failed):
                self.stop_playback()
                if failed:
                    self.notice(str(Trouble("audio")))
            def play(data):
                if (self.play_id != ticket or account != self.book.session
                        or self.book.state.get("pair", {}).get("id") != pair):
                    return
                self.player.start(data, ended)
                self.playing = (button, original)
                button.set_label("Stop playback")
            self.perform(lambda: self.api.audio(account, pair, day, speaker), play)
        button = action(original, clicked)
        body.append(button)

    def archive(self, body):
        body.append(caption("OUR LETTERS"))
        body.append(title("Memories"))
        body.append(action("Our Sunday Letter", self.open_letter))
        search = Gtk.SearchEntry(placeholder_text="Search questions and notes")
        search.set_text(self.query)
        def find(*_):
            self.query = search.get_text()
            self.history()
        search.connect("activate", find)
        body.append(search)
        options = box(horizontal=True)
        options.append(action("Search", find))
        only = Gtk.CheckButton(label="Favourites only", active=self.only_stars)
        def filter_changed(*_):
            self.only_stars = only.get_active()
            find()
        only.connect("toggled", filter_changed)
        options.append(only)
        body.append(options)
        if not self.memories:
            body.append(hint("Try a different phrase or turn off the favourites filter." if self.query or self.only_stars
                             else "Once you both answer, your first question and both replies will appear here."))
        for day in self.memories:
            body.append(caption(date.fromisoformat(day["id"]).strftime("%d %B %Y").upper()))
            body.append(label(day["question"], "question"))
            self.reveal(body, day)
        if self.more:
            body.append(action("Earlier notes", lambda: self.history(more=True)))

    def open_letter(self, week="this", review=False):
        session, pair = self.book.session, self.book.state["pair"]
        def display(page):
            if pair["id"] != self.book.state.get("pair", {}).get("id"):
                return
            changed = self.week_page != page
            if changed:
                edit = self.book.saved_week(page)
                self.week_text = (edit if edit is not None else
                                  compose_week(page, self.book.state["me"]["name"], pair["partner"]))
                self.save()
            self.week_page = page
            self.week_choice = week
            self.week_review = review and not changed
            self.navigate("sunday")
            if review and changed:
                self.notice("Your favourite days changed. We’ve gathered the latest version.")
        self.perform(lambda: self.api.sunday(session, pair["id"], week), display)

    def letter(self, body):
        page = self.week_page
        if not page:
            return
        body.append(caption("WEEK ENDING " + date.fromisoformat(page["ending"]).strftime("%d %B %Y").upper()))
        body.append(title("Our Sunday Letter"))
        if not page["entries"]:
            body.append(mark(84))
            body.append(label("Which day would you keep?", "question"))
            body.append(hint("Choose Favourite on a day you both answered. Its question and your words will go here."))
        elif self.week_review:
            body.append(label("Review before sharing", "question"))
            panel = box(style="sheet")
            panel.append(label(self.week_text))
            body.append(panel)
            body.append(hint("A copy will be unencrypted. Save only in a private location you trust."))
            body.append(primary("Save a copy…", lambda: self.confirm(
                "Choose a file", "Only the text above will leave Twogether. Saving creates a copy outside this app.",
                self.save_letter, destructive=False)))
            body.append(action("Back to editing", lambda: self.open_letter(self.week_choice)))
        else:
            panel = box(style="sheet", gap=10)
            panel.append(label("A letter in your words", "question"))
            text = Gtk.TextView(wrap_mode=Gtk.WrapMode.WORD_CHAR, accepts_tab=False)
            text.update_property([Gtk.AccessibleProperty.LABEL], ["Letter text"])
            text.add_css_class("composer")
            scroll = Gtk.ScrolledWindow(min_content_height=240)
            scroll.set_child(text)
            panel.append(scroll)
            body.append(panel)
            buffer = text.get_buffer()
            buffer.set_text(self.week_text)
            review = primary("Review for sharing", lambda: self.open_letter(self.week_choice, True))
            review.set_sensitive(bool(self.week_text.strip()) and len(self.week_text) <= 24000)
            def changed(*_):
                if self.week_page != page:
                    return
                self.week_text = buffer.get_text(*buffer.get_bounds(), True)
                review.set_sensitive(bool(self.week_text.strip()) and len(self.week_text) <= 24000)
                if len(self.week_text) > 24000:
                    self.notice("Use up to 24,000 characters to save your edit.")
                    return
                self.book.edit_week(page, self.week_text)
                self.save_later()
            def reset():
                if self.week_page != page:
                    return
                self.book.edit_week(page, None)
                self.week_text = compose_week(page, self.book.state["me"]["name"], self.book.state["pair"]["partner"])
                self.save()
                self.render()
            buffer.connect("changed", changed)
            body.append(hint("Edits stay in your keyring on this device. Changing favourite days, unpairing or signing out clears them."))
            body.append(review)
            body.append(action("Restore original…", lambda: self.confirm(
                "Restore original", "This replaces your edits with the words from your favourite days.", reset)))
        previous = self.week_choice == "previous"
        body.append(action("This week" if previous else "Last week",
                           lambda: self.open_letter("this" if previous else "previous")))
        body.append(action("Back to memories", lambda: self.goto("memories")))

    def save_letter(self):
        from gi.repository import GLib
        from letters import write_letter
        page, text = self.week_page, self.week_text
        picker = Gtk.FileDialog(title="Save a private copy", initial_name="Sunday Letter.txt")
        def selected(dialog, result):
            try:
                path = dialog.save_finish(result).get_path()
            except GLib.Error:
                return
            if (page != self.week_page or self.active_page != "sunday" or not self.week_review
                    or page["pairId"] != self.book.state.get("pair", {}).get("id")):
                return
            self.perform(lambda: write_letter(path, text), lambda _: self.notice("Your copy has been saved."))
        picker.save(self.win, None, selected)

    def visit_options(self, body, pair):
        value = pair.get("visit")
        panel = box(style="sheet", gap=8)
        panel.append(label("Our next visit", "companion"))
        if value:
            planned = date.fromisoformat(value)
            days = (planned - date.fromisoformat(self.book.state["today"]["id"])).days
            panel.append(label("That date has passed" if days < 0 else "Today" if days == 0 else
                               "One more sleep" if days == 1 else f"{days} days to go", "question"))
            panel.append(hint(planned.strftime("%d %B %Y")))
        panel.append(action("Change date" if value else "Plan a visit", lambda: self.navigate("visit")))
        if value:
            panel.append(action("Remove date", lambda: self.confirm(
                "Remove for both", "This clears the date for both of you.",
                lambda: self.change("visit", pair=pair["id"], expected=value, visit=""))))
        body.append(panel)

    def visit_picker(self, body):
        from gi.repository import GLib
        pair = self.book.state["pair"]
        expected = pair.get("visit", "")
        today = date.fromisoformat(self.book.state["today"]["id"])
        initial = max(today, date.fromisoformat(expected) if expected else today)
        calendar = Gtk.Calendar()
        value = GLib.DateTime.new_local(initial.year, initial.month, initial.day, 12, 0, 0)
        if hasattr(calendar, "set_date"):
            calendar.set_date(value)
        else:
            calendar.select_day(value)
        calendar.update_property([Gtk.AccessibleProperty.LABEL], ["Visit date"])
        body.append(title("Our next visit"))
        body.append(hint("Both of you will see this date. Count days together in " + pair["zone"] + "."))
        body.append(calendar)
        def accept():
            chosen = calendar.get_date()
            stamp = date(chosen.get_year(), chosen.get_month(), chosen.get_day_of_month())
            if stamp < today:
                self.notice(str(Trouble("visit_date")))
                return
            self.change("visit", pair=pair["id"], expected=expected, visit=stamp.isoformat())
        body.append(primary("Save for both", accept))
        body.append(action("Cancel", lambda: self.navigate("us")))

    def us(self, body):
        me = self.book.state["me"]
        pair = self.book.state.get("pair")
        if not pair:
            body.append(mark())
        body.append(title(me["name"] + (" & " + pair["partner"] if pair else "")))
        if pair:
            try:
                zone = ZoneInfo(pair["zone"])
            except ZoneInfoNotFoundError:
                zone = ZoneInfo("UTC")
            since = local_time(pair["since"]).astimezone(zone).strftime("%d %B %Y")
            body.append(hint(f"Together since {since}. Your day resets at midnight in {pair['zone']}."))
            if pair["streak"]:
                days = "day" if pair["streak"] == 1 else "days"
                body.append(label(f"{pair['streak']} {days} of notes together", "companion"))
            self.visit_options(body, pair)
        else:
            body.append(action("Back to pairing", lambda: self.navigate("pair")))
        row, name = entry("First name", me["name"])
        body.append(row)
        row, zone = entry("Time zone for future invitations", me["zone"])
        body.append(row)
        body.append(primary("Save profile", lambda: self.change("profile", name=name.get_text(), zone=zone.get_text())))
        spanish = me.get("language") == "es"
        body.append(hint("Question language"))
        body.append(action("Read questions in English" if spanish else "Read questions in Spanish",
                           lambda: self.change("language", language="en" if spanish else "es")))
        modes = ["System", "Light", "Dark"]
        theme = Gtk.DropDown.new_from_strings(modes)
        theme.set_selected(modes.index(self.theme.mode))
        theme.update_property([Gtk.AccessibleProperty.LABEL], ["Appearance"])
        def select(*_):
            self.theme.mode = modes[theme.get_selected()]
            self.theme.apply()
        theme.connect("notify::selected", select)
        body.append(label("Appearance", "hint"))
        body.append(theme)
        body.append(hint("Local demo. Only synthetic notes belong here. This service forgets them when it shuts down."))
        body.append(action("Export my notes…", lambda: self.confirm(
            "Choose a file", "Save your own text, dates and questions as unencrypted JSON. Choose a trusted local folder.",
            self.export, destructive=False)))
        body.append(action("Sign out", self.sign_out))
        if pair:
            body.append(action("End this pairing…", lambda: self.confirm(
                "Unpair both accounts", "You’ll both lose access to these notes and favourites. Pairing again starts a new history.",
                lambda: self.change("unpair", pair=pair["id"], confirm=me["id"])), "destructive-action"))
        body.append(action("Delete my account…", lambda: self.confirm(
            "Delete account and history", "This removes your demo account, ends any pairing and deletes the shared history. This can’t be undone.",
            self.delete), "destructive-action"))

    def export(self):
        session = self.book.session
        bound_pair = self.book.state.get("pair", {}).get("id")
        picker = Gtk.FileDialog(title="Save my notes", initial_name="Twogether.json")
        def selected(dialog, result):
            from gi.repository import GLib
            try:
                path = dialog.save_finish(result).get_path()
            except GLib.Error:
                return
            if not session or session != self.book.session or bound_pair != self.book.state.get("pair", {}).get("id"):
                return
            def save():
                data = self.api.call(session, "export", confirm=session["user"]["id"])
                write_export(path, data)
            self.perform(save, lambda _: self.notice("Your export has been saved."))
        picker.save(self.win, None, selected)

    def confirm(self, title_text, message, callback, destructive=True):
        dialog = Gtk.MessageDialog(transient_for=self.win, modal=True, text=title_text,
                                   secondary_text=message, buttons=Gtk.ButtonsType.NONE)
        dialog.add_button("Cancel", Gtk.ResponseType.CANCEL)
        dialog.add_button(title_text, Gtk.ResponseType.ACCEPT).add_css_class("destructive-action" if destructive else "suggested-action")
        dialog.set_default_response(Gtk.ResponseType.CANCEL)
        bound = (self.book.session, self.book.state.get("pair", {}).get("id"))
        def answer(_, response):
            dialog.destroy()
            if response == Gtk.ResponseType.ACCEPT and bound == (self.book.session, self.book.state.get("pair", {}).get("id")):
                callback()
        dialog.connect("response", answer)
        dialog.present()
