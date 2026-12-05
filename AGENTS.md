For hardware artwork, follow the [Blender workflow](docs/design-references.md#blender-workflow). Inspect the current model and capture its camera view through Blender MCP before editing the generator. Judge the rebuilt GLB at the same angle on the running equipment plate.

## Feature parent, story forks, and subagents

For a feature spanning several independently deliverable stories, use the original chat as the feature parent.
The parent owns the feature acceptance criteria, shared interfaces, dependencies, and final cross-story check.
When the user requests forked chats, fork one child chat per story from the parent and give each child its scope, branch or worktree, dependencies, acceptance check, and parent destination.
Otherwise coordinate the stories in the current chat.
Start independent stories in parallel and release dependent work when its interface is ready.

Each story chat coordinates the following subagents and records the revision and result at each handoff.
Give each builder a slice with exclusive file ownership, a written interface, and an observable acceptance check.
Run independent slices in parallel, with each slice progressing through its first three roles in order.

1. **Slice builder** implements the slice through its real caller and returns the diff, revision, and results of focused tests and lint.
2. **Slice reviewer** starts with fresh context, checks the diff against the assignment, and sends concrete defects or missing tests back to the builder.
   Recheck the fix before passing the slice.
3. **Slice simplifier** traces the working path, removes unnecessary complexity, and reruns the slice checks.
   Refer any proposed behavior or interface change to the story coordinator.
4. **Integrator** combines the accepted slices on the story branch, checks their interfaces together, and runs the affected suites and the story acceptance check.
5. **Story reviewer** independently checks the integrated diff against the entire story, including callers outside the slices, failure paths, and what the user actually sees.
6. **Story simplifier** follows the integrated change from its entry point, resolves duplication across slices, and reruns checks affected by cleanup.

The story coordinator routes findings to the owning role and repeats the affected reviews when a fix changes behavior.
After the final edit, rerun the end-to-end acceptance check on the exact revision handed back to the parent.
Include the revision, observed result, evidence, and unresolved decisions in the handoff.
The feature parent reconciles the story handoffs and exercises the cross-story user journey on the combined revision.
For a single-slice story, combine the two reviews and the two simplification passes at story level.
For a prose-only edit, check the diff and its references in the current chat.

For hardware artwork, hand off the Blender camera view and the matching equipment-plate view so the story reviewer can compare markings at phone size.

## Project verification

On the running equipment plate, inspect fine markings, knobs, and the model outline at phone size with the surrounding controls visible.
Exercise the affected control or animation and return to idle to catch overlap, lighting changes, or artwork that obscures the active state.
