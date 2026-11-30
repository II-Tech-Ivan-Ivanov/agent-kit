# Blind first round

For a command whose seats each take a position on the same items (`/spec.align` in ak-spec). The command names
its items (what the seats rule on), its own round (step 4; none is valid) and where the output goes; "you" are its
lead.

1. **Blind.** Each seat writes its first position from the sources alone. Its prompt names no other seat's output
   and carries no other seat's view, and adds: "Blind round: do not read another seat's output and do not message
   another seat until the orchestrator sends you the cross-review; questions go to the orchestrator."
2. **No relay.** In this round you pass nothing from one seat to another. A question is answered from the sources
   or by the user, never with another seat's view; the user's answers (`clarifications.md`, or the command's own
   answer record) go to every seat alike.
3. **Freeze the first positions.** Each output ends with `## Positions`: one line per item, `<item>: <position in
   at most 15 words>`. When every output has passed validation, and before any is shared, copy each seat's lines to
   `<scratchpad>/first-positions.md` under its seat name. They are never edited: a later change of mind is a final
   position, not a new first one.
4. **Then the command's own round** (a negotiation, or none), closed with each seat's final position per contested
   item.
5. **Dissent is recorded.** Every item whose first positions differed, settled or not, gets a line in the output:
   each seat's first position (and its final one, if it changed), who decided (the seats in the round, the seat
   whose `authority` covers it, the lead's synthesis, or the user through `clarify-first`) and the outcome.
