"""Desktop AAC capture. The encoder and muxer write only to a bounded RAM sink."""
import time

from letters import Trouble, valid_audio


class Recorder:
    limit = 45

    def __init__(self):
        self.pipeline = self.timeout = self.sink = self.bus = None
        self.started = self.finishing = None
        self.elapsed = 0
        self.data = bytearray()

    @property
    def active(self):
        return self.pipeline is not None

    def source(self, gst):
        # No synthetic or silent fallback if the input is denied or unavailable.
        return gst.ElementFactory.make("pulsesrc") or gst.ElementFactory.make("pipewiresrc")

    def start(self, update, finished):
        self.cancel()
        try:
            import gi
            gi.require_version("Gst", "1.0")
            from gi.repository import Gst, GLib
            Gst.init(None)
            self.gst, self.loop = Gst, GLib
            source = self.source(Gst)
            if source is None:
                raise Trouble("microphone")
            self.pipeline = Gst.parse_launch(
                "audioconvert name=convert ! audioresample ! "
                "audio/x-raw,rate=44100,channels=1 ! avenc_aac bitrate=64000 ! "
                "aacparse ! mp4mux fragment-duration=500 ! "
                "appsink name=out sync=false max-buffers=100 wait-on-eos=false"
            )
            self.pipeline.add(source)
            if not source.link(self.pipeline.get_by_name("convert")):
                raise Trouble("microphone")
            self.bus = self.pipeline.get_bus()
            self.sink = self.pipeline.get_by_name("out")
            self.update, self.finished = update, finished
            self.opened = time.monotonic()
            if self.pipeline.set_state(Gst.State.PLAYING) == Gst.StateChangeReturn.FAILURE:
                raise Trouble("microphone")
            self.timeout = GLib.timeout_add(100, self._tick)
        except Exception:
            self.cancel()
            raise Trouble("microphone") from None

    def stop(self):
        if not self.active or self.finishing:
            return
        if self.started is None:
            self._complete(False)
            return
        self.finishing = time.monotonic()
        self.update("Finishing your recording…")
        if not self.pipeline.send_event(self.gst.Event.new_eos()):
            self._complete(False)

    def _drain(self):
        for _ in range(100):
            sample = self.sink.emit("try-pull-sample", 0)
            if sample is None:
                break
            buffer = sample.get_buffer()
            size = buffer.get_size()
            if size > 524288 - len(self.data):
                raise Trouble("microphone")
            self.data.extend(buffer.extract_dup(0, size))

    def _tick(self):
        try:
            now = time.monotonic()
            self._drain()
            kinds = self.gst.MessageType
            event = self.bus.pop_filtered(kinds.ERROR | kinds.EOS)
            if event is not None:
                self._drain()
                self._complete(event.type == kinds.EOS and self.finishing is not None)
            elif self.finishing:
                if now - self.finishing > 4:
                    self._complete(False)
            elif self.started is None:
                if self.pipeline.get_state(0).state == self.gst.State.PLAYING:
                    self.started = now
                elif now - self.opened > 10:
                    self._complete(False)
            else:
                self.elapsed = min(self.limit, int(now - self.started))
                self.update(f"Recording 0:{self.elapsed:02d} of 0:45")
                if self.elapsed >= self.limit:
                    self.stop()
        except Exception:
            if self.active:
                self._complete(False)
        return self.loop.SOURCE_CONTINUE if self.active else self.loop.SOURCE_REMOVE

    def _complete(self, ok):
        success = ok and self.elapsed >= 1 and valid_audio(self.data)
        data = (bytes(self.data), self.elapsed) if success else None
        finished = self.finished
        self.cancel()
        finished(data)

    def cancel(self):
        if self.timeout:
            self.loop.source_remove(self.timeout)
        if self.pipeline:
            self.pipeline.set_state(self.gst.State.NULL)
        self.pipeline = self.timeout = self.sink = self.bus = None
        self.update = self.finished = self.started = self.finishing = None
        self.data.clear()
        self.elapsed = 0
