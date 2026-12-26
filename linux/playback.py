"""A bounded, in-memory M4A pipeline. Bytes never become a file or URI."""

from letters import Trouble


class Player:
    def __init__(self):
        self.pipeline = None
        self.timer = None
        self.bus = None
        self.ended = None

    def output(self, gst):
        return gst.ElementFactory.make("autoaudiosink")

    def start(self, data, ended):
        self.stop()
        try:
            import gi
            gi.require_version("Gst", "1.0")
            from gi.repository import Gst, GLib
            Gst.init(None)
            self.gst, self.loop = Gst, GLib
            self.pipeline = Gst.parse_launch(
                "appsrc name=clip format=bytes max-bytes=524288 ! qtdemux name=container "
                "container.audio_0 ! queue ! aacparse ! avdec_aac ! audioconvert ! audioresample name=pcm"
            )
            sink = self.output(Gst)
            if not sink:
                raise Trouble("audio")
            self.pipeline.add(sink)
            if not self.pipeline.get_by_name("pcm").link(sink):
                raise Trouble("audio")
            self.bus = self.pipeline.get_bus()
            self.bus.add_signal_watch()
            self.message = self.bus.connect("message", self._message)
            self.ended = ended
            source = self.pipeline.get_by_name("clip")
            source.set_property("size", len(data))
            if self.pipeline.set_state(Gst.State.PLAYING) == Gst.StateChangeReturn.FAILURE:
                raise Trouble("audio")
            buffer = Gst.Buffer.new_allocate(None, len(data), None)
            buffer.fill(0, data)
            if source.emit("push-buffer", buffer) != Gst.FlowReturn.OK:
                raise Trouble("audio")
            if source.emit("end-of-stream") != Gst.FlowReturn.OK:
                raise Trouble("audio")
            self.timer = GLib.timeout_add_seconds(48, self._timeout)
        except Exception:
            self.stop()
            raise Trouble("audio") from None

    def _message(self, bus, message):
        if bus is not self.bus:
            return
        kinds = self.gst.MessageType
        if message.type in (kinds.EOS, kinds.ERROR):
            self._finish(message.type == kinds.ERROR)

    def _timeout(self):
        self.timer = None
        self._finish(True)
        return self.loop.SOURCE_REMOVE

    def _finish(self, failed):
        ended = self.ended
        self.stop()
        if ended:
            ended(failed)

    def stop(self):
        if self.timer:
            self.loop.source_remove(self.timer)
            self.timer = None
        if self.bus:
            self.bus.disconnect(self.message)
            self.bus.remove_signal_watch()
            self.bus = None
        if self.pipeline:
            self.pipeline.set_state(self.gst.State.NULL)
            self.pipeline = None
        self.ended = None
