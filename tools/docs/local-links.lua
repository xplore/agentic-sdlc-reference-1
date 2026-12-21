-- Pandoc filter: links between repository files (relative paths) mean nothing inside a Word
-- document, so keep their text and drop the link. Web links (http, https, mailto) stay.
function Link(link)
  if link.target:match("^%a[%w+.-]*:") or link.target:match("^#") then
    return nil
  end
  return link.content
end
