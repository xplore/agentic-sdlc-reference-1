-- Pandoc filter: replaces ```mermaid code blocks with rendered PNG images so the
-- Word copy shows the same coloured diagrams GitHub renders from Markdown.
local cache = os.getenv("MERMAID_CACHE") or "/tmp/mermaid-cache"
local cfg = os.getenv("MERMAID_PUPPETEER_CONFIG") or ""
local mmdc = os.getenv("MMDC") or "npx mmdc"
os.execute("mkdir -p " .. cache)

function CodeBlock(block)
  if not block.classes:includes("mermaid") then return nil end
  local name = cache .. "/" .. pandoc.sha1(block.text)
  local png = name .. ".png"
  local f = io.open(png, "r")
  if f then
    f:close()
  else
    local src = io.open(name .. ".mmd", "w")
    src:write(block.text)
    src:close()
    local p = cfg ~= "" and (" -p " .. cfg) or ""
    local ok = os.execute(mmdc .. p .. " -q -b white -s 2 -i " .. name .. ".mmd -o " .. png)
    if not ok then
      io.stderr:write("mermaid render failed, keeping code block\n")
      return nil
    end
  end
  -- "%% layout: landscape" in the diagram asks for its own landscape page in Word
  local alt = block.text:find("%%%% layout: landscape") and "landscape" or "diagram"
  return pandoc.Para({ pandoc.Image({ pandoc.Str(alt) }, png) })
end
