{ writers }:
writers.writePython3Bin "nixarchy-vm-mcp-registration" { } ''
  import json
  import os
  import stat
  import sys
  import tempfile
  import tomllib
  from pathlib import Path

  action, target, section, fragment = sys.argv[1:]
  path = Path(target)
  key = "nixarchy-vm"
  toml = section == "mcp_servers"


  def unique(pairs):
      result = dict(pairs)
      if len(result) != len(pairs):
          raise ValueError("duplicate JSON key")
      return result


  def parse(text):
      if toml:
          return tomllib.loads(text)
      return json.loads(text, object_pairs_hook=unique, parse_constant=invalid)


  def invalid(value):
      raise ValueError(value)


  def update():
      if path.is_symlink() or not path.is_file():
          return
      expected = Path(fragment).read_text()
      try:
          text = path.read_bytes().decode()
          old = parse(text)
          entries = old.get(section, {})
          if action == "can-merge":
              return isinstance(entries, dict) and key not in entries
          if action == "can-append":
              # TOML also permits quoted and dotted keys.
              combined = parse(text + "\n" + expected)
              return (isinstance(entries, dict) and key not in entries and
                      combined[section][key] == parse(expected)[section][key])
          if action != "remove":
              raise ValueError("unknown registration action")
          if entries.get(key) != parse(expected)[section][key]:
              return
          del entries[key]
          if toml:
              if text.count(expected) != 1:
                  return
              before, after_table = text.split(expected)
              header = ("\n# the nixarchy VM MCP server -- added by nixarchy. "
                        "Delete this block to be rid of it;\n"
                        "# programs.nixarchy in your configuration decides "
                        "whether it comes back.\n")
              result = before.removesuffix(header) + after_table
              after = parse(result)
              if section not in after and not entries:
                  del old[section]
              if after != old:
                  return
          else:
              result = json.dumps(old, indent=2, ensure_ascii=False) + "\n"
      except (ValueError, KeyError, AttributeError, TypeError):
          return
      with tempfile.NamedTemporaryFile(dir=path.parent, delete=False) as out:
          try:
              out.write(result.encode())
              out.flush()
              os.fchmod(out.fileno(), stat.S_IMODE(path.stat().st_mode))
              os.replace(out.name, path)
          finally:
              Path(out.name).unlink(missing_ok=True)


  outcome = update()
  if action in ("can-append", "can-merge"):
      sys.exit(0 if outcome else 1)
''
