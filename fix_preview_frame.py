import pathlib

p = pathlib.Path(r"D:\flox\lib\iptv_screen.dart")
txt = p.read_text(encoding="utf-8")

marker = "class _EpgInfoFrame extends StatelessWidget {"
idx = txt.find(marker)
if idx != -1:
    before = txt[:idx]
    # Trim trailing stray closing braces/parens at the end of _PreviewFrame
    before_trimmed = before.rstrip()
    lines = before_trimmed.splitlines(keepends=True)
    while lines and lines[-1].strip() in ("}", "),", "],", ");"):
        lines.pop()
    clean_closing = (
        "              ],\n"
        "            ), // Row\n"
        "          ],\n"
        "        ), // Column\n"
        "      ],\n"
        "    ), // Column\n"
        "  ), // Padding\n"
        "  ],\n"
        "  ), // Stack\n"
        "  ), // Container\n"
        "  ); // GestureDetector\n"
        "  }\n"
        "}\n\n"
    )
    p.write_text("".join(lines) + clean_closing + txt[idx:], encoding="utf-8")
    print("[OK] Restored clean closing structure for _PreviewFrame before _EpgInfoFrame")
