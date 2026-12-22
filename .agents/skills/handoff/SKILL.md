---
name: handoff
description: Use when the user asks for a handoff
---

# Handoff

A handoff is a file that briefs another agent on one task. That agent starts in a new session and
knows nothing about this one. It gets only the file and the repo.

Handoffs are temporary, private, and local to this machine. They have no use after the task is done,
and they are never documentation. Never commit or share a handoff, and never mention one in code,
docs, commits, issues, or PRs.

## Two uses

**Continue a task.** The work started in this session and the next agent finishes it. Write what the
user asked for, what was decided, and where the work stands now.

**Prepare a task.** The work has not started. Write only about the new task. Leave out everything in
this session that is not about that task, and do not mention that you left it out. Read the related
code so that you can point to the correct files, but do not start the work.

If you cannot tell what the task is, or which use the user wants, ask.

## Write the file

Save it as `data/handoffs/YYYY-MM-DD-<task-slug>.md` in the project root. Start with this line:

> Temporary, private work file. Do not commit it, share it, or mention it anywhere.

Then write these sections. Skip a section that has nothing to say.

- **Goal:** what the user wants, the requirements and limits they gave, and how to tell that the
  task is done. Quote the user when the exact words matter.
- **Start here:** the skills to load and the files, plans, issues, or URLs to open first, each with
  the reason.
- **Context:** decisions and their reasons, and facts that are hard to find in the code.
- **State:** what is done, what is unfinished or broken, and what was tried and why it failed. Only
  for a continued task.
- **Next steps:** the remaining work, in order. For a new task, write only the steps that the user
  gave you. Do not invent a plan.
- **Open questions:** what you did not verify, and what the user must decide.

Rules for the text:

- Keep a sentence only if the next agent needs it to do the task.
- Point to plans, issues, docs, and code. Do not copy them.
- State something as fact only if you verified it. Put everything else in **Open questions**.
- Load the `writing-docs` skill and follow its relevant rules. Handoff can include historical and
  future things like failed attempts and next steps.

## Before you finish

Read the file as if you had never seen this session. Add what is missing, delete what the task does
not need, and make sure that every path, name, and command exists.

## Final re-check

Re-read the whole file one more time, verify that it properly adheres to the doc-writing skill and
rules above.

Then give the user the full absolute path as plain text, not as a link.
