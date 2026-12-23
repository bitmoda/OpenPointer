# Brand

OpenPointer brand files live here.

The slogan is **Multimodal computer remote.**

The wordmark and slogan use Instrument Sans. Instrument Sans is licensed under the SIL Open Font License, so it can be used, embedded, and served in CSS on every platform with no royalty. The lockup files already contain the letter outlines. For live text, load the files in [fonts/](fonts/) and set `font-family: "Instrument Sans", sans-serif`. Use weight 600 for the wordmark and weight 400 for the slogan.

```css
@import url("fonts/instrument-sans.css");

body {
  font-family: "Instrument Sans", sans-serif;
}
```

The brand has a light lockup and a dark lockup. Use the one that matches the field.

| Role | Light | Dark |
| --- | --- | --- |
| Field | `#F7F8FB` | `#000000` |
| Ink | `#111111` | `#FFFFFF` |
| Ring | `#62A8F0` | `#62A8F0` |
| Slogan | `#5C6570` | `#B8B8B8` |

The mark is the flat blue shape. The hole shows the field behind it.

| Path | What it is |
| --- | --- |
| [logo/](logo/) | Mark, lockup, toolbar icon, and print masters |
| [fonts/](fonts/) | Instrument Sans web fonts, CSS, and license |
