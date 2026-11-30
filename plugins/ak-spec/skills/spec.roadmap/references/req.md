# req <EP-n | phase/epic>

The why-lines and the high-level requirements of one epic. `ak-roadmap find <id>` gives its
`requirements.md`; read it and its phase's `phase.md`.

1. **Why-lines.** Ask, one per message, each line that is missing or still a placeholder:
   - **Problem:** one sentence, with its evidence (`evidence: <source>`) or
     `Assumption — validate via <method>`.
   - **Outcome:** which part of the phase's success signal this epic moves. An epic that moves none
     goes to the user to justify, move or drop.
   - **Out of scope:** what the epic does not do, `— because <reason>`.
   - **Depends on:** the `EP-n` ids it needs first, or `none`.
2. **HR lines.** One sentence each, which the user agrees with: `- **HR-n**: <text>`, the number from
   `ak-roadmap next-id HR`.
   - **Change:** show the stories that cite the id (`grep -rn 'HR-n' <epic folder>`) with the edit;
     they are updated in the same change by `/spec.specify`, never silently.
   - **Drop:** ask the reason and what brings it back (`never` is valid), then rewrite the line as
     `- **HR-n**: ~~<text>~~ — dropped <today>: <reason> · back when: <trigger>`. Strike the text,
     never the id; never delete or renumber the line.
3. Write through the edit protocol.
