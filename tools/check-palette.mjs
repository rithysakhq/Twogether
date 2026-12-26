import assert from "node:assert/strict"
import { readFileSync } from "node:fs"

const read = path => readFileSync(new URL("../" + path, import.meta.url), "utf8")
const compose = read("android/app/src/main/kotlin/app/twogether/android/Design.kt")

// Compare actual xcassets and Compose role declarations. System chrome, disabled
// states, native overlays, font choices and anti-aliasing need a separate review.
const roles = {
  Paper: "background", Sheet: "surfaceContainerLowest", Ink: "onSurface",
  Muted: "onSurfaceVariant", Berry: "primary", OnBerry: "onPrimary",
  Teal: "secondary", Danger: "error", Seam: "outlineVariant",
}

function srgb(hex) {
  return hex.match(/../g).map(s => parseInt(s, 16) / 255)
}
function luminance(hex) {
  const [r, g, b] = srgb(hex).map(c => c <= 0.04045 ? c / 12.92 : ((c + 0.055) / 1.055) ** 2.4)
  return 0.2126 * r + 0.7152 * g + 0.0722 * b
}
function contrast(a, b) {
  const [dark, light] = [luminance(a), luminance(b)].sort((x, y) => x - y)
  return (light + 0.05) / (dark + 0.05)
}

assert.equal(contrast("000000", "FFFFFF"), 21)
for (const theme of ["Light", "Dark"]) {
  const block = compose.split("val " + theme + "Ink = ")[1].split("\n)")[0]
  const android = Object.fromEntries(Array.from(
    block.matchAll(/(\w+) = Color(?:\(0xFF([A-F0-9]{6})\)|\.White)/g), match => [match[1], match[2] ?? "FFFFFF"]))
  const palette = {}
  for (const [name, role] of Object.entries(roles)) {
    const { colors } = JSON.parse(read("apple/Shared/Colors.xcassets/" + name + ".colorset/Contents.json"))
    const token = colors.find(c => Boolean(c.appearances?.some(a => a.value === "dark")) === (theme === "Dark"))
    const { red, green, blue, alpha } = token.color.components
    assert.equal(Number(alpha), 1)
    const hex = [red, green, blue].map(c => c.slice(2)).join("")
    assert.equal(hex, android[role], name + " and " + role + " diverged")
    palette[name] = hex
  }
  for (const fg of ["Ink", "Muted", "Berry", "Teal", "Danger", "OnBerry"]) {
    const backgrounds = fg === "OnBerry" ? ["Berry"] : ["Paper", "Sheet"]
    const ratios = backgrounds.map(bg => contrast(palette[fg], palette[bg]))
    console.log(theme, fg, backgrounds.join("/"), ratios.map(x => x.toFixed(2)).join("/"))
    assert.ok(Math.min(...ratios) >= 4.5, theme + " " + fg + " text contrast")
  }
  assert.ok(contrast(android.primaryContainer, android.onPrimaryContainer) >= 4.5)
  assert.ok(contrast(android.surface, android.outline) >= 3)
}
