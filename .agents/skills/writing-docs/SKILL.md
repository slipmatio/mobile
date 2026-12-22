---
name: writing-docs
description:
  Use always when you write or edit code comments, docstrings or docs, and when you change code that
  they describe.
---

# Writing Docs

These rules apply to code comments, docstrings and docs (Markdown files).

The reader is an experienced developer or an AI agent who also reads the code. If you are not sure
that the reader needs a sentence, leave it out.

## Language

Do not write in your default style. It is too long and too complicated. Write ASD-STE100 Simplified
Technical English:

- **Short:** one fact per sentence. Delete every word that is not needed.
- **Simple:** common words, active voice, present tense.
- **Clear:** easy to understand on the first read. Use exact names and standard technical terms.
  Explain only project-specific terms.
- **Nothing extra:** no introductions, summaries, filler, idioms or em dashes.

Bad: "It's worth noting that this helper is leveraged to ensure tokens are robustly refreshed prior
to expiry."

Good: "Refresh the token early. The API clock can be ahead of ours."

## Content

- **Add information that the code does not show.** Never restate or copy code.
- **Describe only the subject, as it is now.** Never write things like "CSV export was removed",
  "CSV is not supported" or "the login refactor is done".
- **Write only facts that you verified.**

## Comments and docstrings

Most code needs no comment. Write one only to explain:

- why the code must be this way
- what breaks if the code changes
- how a complex part works
- what an important feature is for

Keep it minimal. It must be clear on its own and stay true when the code around it changes.

Bad: `// Fetch the user again`

Good: `// Keep this second request. The SPA cannot trust auth state that the server injects.`

## Docs

Docs do not explain single pieces of code. Write a comment if the rules above allow it. If not,
write nothing.

Docs are for the big picture: where to start, workflows, design reasons, product rules and
conventions that no tool checks.

Keep each fact in one place. Link to it from other docs.

## References

- **Short-lived docs** (research, plans, handoffs): many. Give the source of every finding: file and
  line, URL, issue or commit.
- **Long-lived docs** (README, guides, skills): few. Include only what the reader must open. Use
  paths and names, not line numbers, counts or lists of values.
- **Comments and docstrings:** almost none.

## Remove old text

A wrong comment is worse than no comment. When you change code, read the comments in the same file
and the docs about that code. Fix or delete everything that is wrong, outdated or unnecessary.

## Check your text

Go through every sentence that you wrote or changed. Delete it if the reader does not need it.
Rewrite it if it breaks a rule. Make sure that every path, name, command and link exists.

## Final re-check

Open each changed file again. Read its text from the start, as a person who knows nothing about your
task. Verify that every sentence is necessary, true and follows all the rules above. Fix or delete
the rest.
