# Re-creation profile

Use this profile when a product rebuilds the capability of an existing reference
product as original code, such as a commercial application whose code, assets,
and data the project may not copy. Kickoff loads it when the kickoff names a
reference product and lists it in the project record's `profiles`, so every
later session reads it. It adds rules to [CORE.md](../CORE.md) and stays as
shipped; project-specific rules go in the project's instructions. The user's
scope, the project's instructions, and the reference's license terms still
govern.

## Boundary first

Before any extraction, write the reference boundary as the first paragraph of
the project's instructions, where every worker reads it. It covers four points:

- What the reference may be used for, such as labels, layout, shortcuts, the
  mouse mapping, workflow, and the feature list.
- What it may never be used for, such as code, binaries, libraries, icons,
  images, sample data, and anything that touches its licensing.
- Whether the reference may be run. Running it needs a license the user holds
  and the user's permission. Without both, treat the reference as a
  specification to read: read its text metadata in place, and never run,
  unpack, copy, or decompile its installers or binaries.
- Naming. The product keeps its own name and icons, and trademarked names get
  the project's own wording. How closely labels follow the reference is one of
  the exactness rules that the user decides at the map gate.

Create an ignored private-analysis folder, and add it to `.gitignore`, before
the first extraction. Keep raw extracts, captures, interface dumps, and file
listings there. Never commit or redistribute it, and never repeat license data,
host or machine IDs, or personal names from it in records or reports.

List the public sources that behavior will come from before code depends on
them: vendor manuals and datasheets, standards, published papers and worked
examples, open-source code whose license allows porting, and the user's own
repositories. Record each source with its version and license in a sources
document.

A project that adopts this profile after extraction has started writes the
boundary now, moves its raw extracts into the private-analysis folder after the
`--cited` check that CORE requires before removing project files, and records
what the earlier extracts contain. Extracts already committed stay in the Git
history; tell the user before any push.

## Running the reference

When the user allows running the reference, drive it only through the routes
the user approved, and ask before any keyboard or mouse control of the desktop.
Never save changes to a reference input: record its hash before each session
and check it afterward.

## Extract the reference

Write a reference document of facts read from the reference's layout metadata
or captures: menus or ribbon tabs, panels, commands, viewers, dialogs,
shortcuts, and the mouse mapping, with their exact labels. Mark sizes and
positions that the source does not give as approximate. Build the
[feature map](../CONTRACTS.md#feature-map) from it, with the reference
document's section as each row's `reference`.

At the map gate, bring the user the exactness rules to decide: how closely
labels, layout, and behavior follow the reference, what may differ, such as
theme colors, and the target window sizes and display scales.

## Parity

A receipt shows that a row works as the project specified it. A claim that the
row matches the reference needs a recorded comparison with the reference's own
output on the same inputs, with its tolerance set before the comparison. Label
that evidence with every category that applies: an observation of the running
reference is a `MEASUREMENT`, and an output that both tools simulate stays a
`SIMULATION`. Without that comparison, parity is by reference only. Say so in
the validation documents, and say which numbers are estimates from public
sources.

Claim interoperability only for formats the project tested. List proprietary
formats that the project cannot read or write as known limitations.
