"""Use a desktop Secret Service collection. No filesystem credential fallback."""
from letters import Trouble


class Vault:
    def __init__(self):
        try:
            import gi
            gi.require_version("Secret", "1")
            from gi.repository import Secret
            self.secret = Secret
            self.schema = Secret.Schema.new(
                "app.twogether.Letters.Local", Secret.SchemaFlags.NONE,
                {"environment": Secret.SchemaAttributeType.STRING})
            self.attributes = {"environment": "synthetic-v1"}
        except (ImportError, ValueError):
            self.secret = None

    def read(self):
        if self.secret is None:
            raise Trouble("storage")
        try:
            return self.secret.password_lookup_sync(self.schema, self.attributes, None)
        except Exception:
            raise Trouble("storage") from None

    def write(self, value):
        if self.secret is None:
            raise Trouble("storage")
        try:
            if value is None:
                self.secret.password_clear_sync(self.schema, self.attributes, None)
            elif not self.secret.password_store_sync(
                self.schema, self.attributes, self.secret.COLLECTION_DEFAULT,
                "Twogether · local letters", value, None
            ):
                raise Trouble("storage")
        except Exception:
            raise Trouble("storage") from None
