module Assistant
  # Markdown acotado para las respuestas del asistente: subtítulos, negritas, listas, tablas y
  # enlaces internos del panel (/admin/...). Es seguro por construcción: TODO el texto se escapa
  # antes de armar el HTML y solo se generan las etiquetas de esta lista; no pasa HTML del modelo.
  # Además se aplica el sanitizador de Rails como segunda barrera.
  module Markdown
    module_function

    ALLOWED_TAGS = %w[p strong em ul ol li h3 h4 table thead tbody tr th td a div br code].freeze
    ALLOWED_ATTRIBUTES = %w[href class].freeze
    INTERNAL_LINK = %r{\A/admin(?:/[A-Za-z0-9_\-]+)*/?(?:\?[A-Za-z0-9_\-=&%.]*)?(?:#[A-Za-z0-9_\-]+)?\z}
    TOTAL_LABEL = /\A\s*(\*\*)?\s*(total|saldo)/i

    def render(text)
      html = blocks(text.to_s.gsub("\r\n", "\n").strip).join("\n")
      ActionController::Base.helpers.sanitize(html, tags: ALLOWED_TAGS, attributes: ALLOWED_ATTRIBUTES)
    end

    def blocks(text)
      lines = text.split("\n")
      out = []
      paragraph = []
      flush = lambda do
        out << "<p>#{paragraph.map { |l| inline(l) }.join('<br>')}</p>" if paragraph.any?
        paragraph = []
      end

      i = 0
      while i < lines.size
        line = lines[i]
        if line.strip.empty?
          flush.call
          i += 1
        elsif (m = line.match(/\A\s*(\#{1,4})\s+(.+)\z/))
          flush.call
          out << "<#{m[1].size <= 2 ? 'h3' : 'h4'}>#{inline(m[2])}</#{m[1].size <= 2 ? 'h3' : 'h4'}>"
          i += 1
        elsif table_start?(lines, i)
          flush.call
          rows = []
          while i < lines.size && lines[i].strip.start_with?("|")
            rows << lines[i]
            i += 1
          end
          out << table(rows)
        elsif line.match?(/\A\s*([-*•])\s+/)
          flush.call
          items = []
          while i < lines.size && lines[i].match?(/\A\s*([-*•])\s+/)
            items << lines[i].sub(/\A\s*([-*•])\s+/, "")
            i += 1
          end
          out << "<ul>#{items.map { |item| "<li>#{inline(item)}</li>" }.join}</ul>"
        elsif line.match?(/\A\s*\d+[.)]\s+/)
          flush.call
          items = []
          while i < lines.size && lines[i].match?(/\A\s*\d+[.)]\s+/)
            items << lines[i].sub(/\A\s*\d+[.)]\s+/, "")
            i += 1
          end
          out << "<ol>#{items.map { |item| "<li>#{inline(item)}</li>" }.join}</ol>"
        else
          paragraph << line.strip
          i += 1
        end
      end
      flush.call
      out
    end

    def table_start?(lines, i)
      lines[i].strip.start_with?("|") && lines[i + 1].to_s.strip.match?(/\A\|?\s*:?-{2,}:?\s*(\|\s*:?-{2,}:?\s*)*\|?\z/)
    end

    def table(rows)
      header = cells(rows[0])
      aligns = cells(rows[1]).map { |c| c.end_with?(":") ? "num" : nil }
      body = rows[2..].map { |row| cells(row) }
      html = +"<div class=\"assistant-table-wrap\"><table class=\"assistant-table\"><thead><tr>"
      header.each_with_index { |cell, idx| html << "<th#{align(aligns[idx])}>#{inline(cell)}</th>" }
      html << "</tr></thead><tbody>"
      body.each do |row|
        css = row.first.to_s.match?(TOTAL_LABEL) ? " class=\"assistant-table-total\"" : ""
        html << "<tr#{css}>"
        header.each_index { |idx| html << "<td#{align(aligns[idx])}>#{inline(row[idx].to_s)}</td>" }
        html << "</tr>"
      end
      html << "</tbody></table></div>"
    end

    def align(kind)
      kind ? " class=\"#{kind}\"" : ""
    end

    def cells(row)
      row.strip.delete_prefix("|").delete_suffix("|").split("|").map(&:strip)
    end

    # Negritas, cursivas, código y enlaces internos. Todo lo demás se escapa.
    def inline(text)
      out = +""
      rest = text.to_s
      pattern = /\[([^\]]+)\]\(([^)\s]+)\)|\*\*(.+?)\*\*|`([^`]+)`|(?<![*\w])_([^_]+)_(?![\w])/
      while (m = rest.match(pattern))
        out << escape(m.pre_match)
        if m[1]
          label = inline(m[1])
          out << (m[2].match?(INTERNAL_LINK) ? "<a href=\"#{escape(m[2])}\">#{label}</a>" : label)
        elsif m[3]
          out << "<strong>#{inline(m[3])}</strong>"
        elsif m[4]
          out << "<code>#{escape(m[4])}</code>"
        else
          out << "<em>#{escape(m[5])}</em>"
        end
        rest = m.post_match
      end
      out << escape(rest)
    end

    def escape(text)
      ERB::Util.html_escape(text.to_s)
    end
  end
end
