---
status: approved
issue: 2026
intent: intent/2026-12-01-2026-microvm-scoped-secrets.md
---

# Spec: Scope credentials to one disposable MicroVM

## Design

An operator selects a disposable VM, gives a variable a name, and imports its value from one runtime source. Listing that VM shows its configured variable names. Clearing its secrets removes all configured values. Removing the VM also removes its secret state. These operations apply to every supported disposable template, including the agent templates.

Accept names that match `[A-Za-z_][A-Za-z0-9_]*` in ASCII. Validate the entire name before using it as a filename or metadata field. The VM manifest and list output may contain names only. Keep values, provider references and source paths out of metadata. Values must also stay out of Nix inputs, the store, command arguments, shell history, status output, and migration or runner logs.

Each import reads exactly one value:

- **Standard input.** Read bytes through EOF. Accept an empty value and preserve spaces, embedded newlines and every trailing newline. Reject a value containing NUL because a process environment cannot represent it.
- **1Password.** Resolve one item field that the selected host profile explicitly authorizes. Check that authorization before invoking the provider. Read the field through a private pipe in a mode that preserves its bytes. A missing authorization, unavailable provider, failed read or unsupported byte representation fails the import. Discard partial output and return a diagnostic that identifies the failed operation without replaying provider output.
- **agenix.** Accept one explicit absolute path to a regular file in an authorized agenix runtime directory. Reject relative paths, traversal, globs, directories, special files and unsafe links. Open and verify the file relative to a trusted directory descriptor so a path swap cannot redirect the read. If the caller needs elevated access, grant it only to the read of that authorized file. The caller creates and owns all VM state. If the host cannot enforce the file boundary, refuse the import.

Keep each VM’s values in its own caller-owned `0700` directory, with one `0600` regular file per name. Use a trusted parent and verify ownership, permissions and file type before use. Refuse symlinks at the private directory or its entries. Anchor creation, replacement and deletion to verified directory descriptors. Never truncate a pre-existing entry in place. Read the complete input into a fresh private file, check the source’s success and the value’s validity, then atomically replace the named file. A failed import removes the temporary file and preserves the previous value and name listing.

Use the CLI manifest, workdir and fixed share flow planned in #2024 as the integration point. Confirm that contract against the landed share work in #2024 and #2025. At launch, give the selected VM a private snapshot of its configured values through a **separate fixed, read-only export** mounted at `/run/nixarchy-secrets`. The shared guest configuration in `modules/microvm/guest.nix` and the template inventory in `data/microvm-templates.nix` define where to check coverage. Keep both stored values and snapshots outside the staging and worktree shares. Refuse a launch if either share would expose private state through an ancestor directory or a resolved path. An empty configuration yields an empty mount.

**Updates take effect on the next launch.** Serialize imports, listing, snapshot creation, clear and removal for the same VM. A launch sees one complete configuration. Clearing a running VM’s configuration affects its next launch. Its current snapshot stays readable until that run ends. Release the snapshot after the runner stops, including on launch failure. Recover abandoned snapshots after confirming their runner has exited. VM removal must wait for an active export to be released, or report that the VM is busy. Report successful removal only after deleting the stored values and snapshots.

A guest user can start a shell with the mounted variables in its environment. The guest launcher reads each validated file as bytes and passes name/value entries directly in the new process environment. It must preserve the same bytes as the file, including trailing newlines, and keep them out of arguments, tracing and diagnostics. It must never evaluate a value as shell text. The host runner and provider processes do not inherit the imported variables.

## Alternatives rejected

Sharing an agenix directory or using the staging share would expose unrelated files. Keeping values in the manifest would copy credentials into ordinary VM inspection and migration paths. Generating shell assignments would make quoting and newline handling part of the security boundary. A live export would allow the credentials visible to a workload to change during a run.

## Risks

A workload can read any credential given to its VM. Processes with sufficient guest permissions can also inspect the shell environment. Clearing host state cannot revoke a credential the workload has copied. Use scoped, short-lived credentials. Agent guests retain their existing egress policy.

Two host integration details need verification. The 1Password profile must authorize the requested field and support a byte-preserving read. The agenix runtime layout must provide a trusted directory anchor, including across generation changes. Either import must fail closed when its host cannot establish those conditions.

## Verification

Use dummy bytes, a stub 1Password provider and a synthetic agenix runtime directory. The acceptance checks use two disposable VMs with the same variable name and different values.

- Verify that each guest reads only its own bytes at `/run/nixarchy-secrets`. Attempt a write from guest root and require a read-only filesystem failure. Check both ordinary shares for reachability of stored values and snapshots, and exercise a workdir that would expose their parent.
- Compare the guest shell environment byte for byte with empty, multiline and trailing-newline inputs. Include quotes, dollar signs, backticks and command substitution text. Check that the text stays literal and produces no side effects. Reject a NUL-containing replacement and verify the old value survives.
- Exercise an unauthorized 1Password field, a provider that emits dummy bytes on both output streams before failing, and agenix paths with an unsafe parent, a linked leaf or a special file. Verify that denied reads cannot return unrelated data, failures preserve the previous value, and VM state stays caller-owned. Check modes and attempt a private-directory or destination-link swap against a dummy file outside the VM state.
- Inspect the manifest, listing, arguments, diagnostics and migration and runner logs for a unique dummy marker. Only the variable name may appear in VM metadata. Confirm that every supported disposable template receives the fixed export and that an agent run retains its egress policy.
- Race launch with replacement and clear. Verify that the running VM sees a complete snapshot, the next launch sees the updated configuration, and the second VM keeps its own values. Check cleanup after normal exit, failed launch, abandoned-run recovery and removal. Demonstrate that the isolation and read-only checks each fail when their corresponding protection is deliberately removed.
