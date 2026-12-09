import birdie
import lustre/element
import lustre/element/html
import ui_system/layout/cluster

fn items() {
  [html.span([], [html.text("gleam")]), html.span([], [html.text("lustre")])]
}

pub fn cluster_default_test() {
  cluster.cluster([], items())
  |> element.to_string
  |> birdie.snap(title: "cluster default")
}

pub fn cluster_variants_test() {
  html.div([], [
    cluster.cluster([cluster.from_start(), cluster.align_start()], items()),
    cluster.cluster([cluster.from_end(), cluster.align_centre()], items()),
    cluster.cluster([cluster.align_end(), cluster.packed()], items()),
    cluster.cluster([cluster.stretch(), cluster.tight()], items()),
    cluster.cluster([cluster.relaxed()], items()),
    cluster.cluster([cluster.loose()], items()),
    cluster.of(html.ul, [cluster.space("1ch")], [html.li([], [])]),
  ])
  |> element.to_string
  |> birdie.snap(title: "cluster variants")
}
