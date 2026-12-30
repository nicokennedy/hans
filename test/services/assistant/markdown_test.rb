require "test_helper"

# Markdown de las respuestas: formato útil y nada de HTML ni enlaces externos del modelo.
class Assistant::MarkdownTest < ActiveSupport::TestCase
  def render(text)
    Assistant::Markdown.render(text)
  end

  test "negritas, listas, subtítulos y párrafos" do
    html = render("### Resumen\n**Total: $24.000**\n\n- uno\n- dos\n\n1. a\n2. b")
    assert_includes html, "<h4>Resumen</h4>"
    assert_includes html, "<strong>Total: $24.000</strong>"
    assert_includes html, "<ul><li>uno</li><li>dos</li></ul>"
    assert_includes html, "<ol><li>a</li><li>b</li></ol>"
  end

  test "tablas con números a la derecha, desplazables y la fila de total destacada" do
    html = render("| Producto | Importe |\n|---|---:|\n| Alfajor | $1.200 |\n| **Total** | **$1.200** |")
    assert_includes html, %(<div class="assistant-table-wrap"><table class="assistant-table">)
    assert_includes html, %(<td class="num">$1.200</td>)
    assert_includes html, %(<tr class="assistant-table-total">)
  end

  test "escapa HTML y scripts del modelo o de una imagen" do
    html = render(%(<script>alert(1)</script> <img src=x onerror=alert(1)> **ok**))
    assert_not_includes html, "<script"
    assert_not_includes html, "<img"
    assert_includes html, "&lt;script&gt;"
    assert_includes html, "<strong>ok</strong>"
  end

  test "solo enlaces internos del panel; los externos o javascript quedan como texto" do
    assert_includes render("[pedido](/admin/orders/12)"), %(<a href="/admin/orders/12">pedido</a>)
    assert_includes render("[cuenta](/admin/customers/5/account?via=assistant)"), %(href="/admin/customers/5/account?via=assistant")
    [%([x](https://evil.example)), %([x](javascript:alert(1))), %([x](//evil.example/admin)), %([x](/admin/../users))].each do |text|
      assert_not_includes render(text), "<a", text
    end
  end
end
