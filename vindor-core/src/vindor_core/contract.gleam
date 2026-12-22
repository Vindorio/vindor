//// A contract notice as Vindor stores it: one row of the notices list,
//// the same on the server and in the page.

pub type Contract {
  Contract(
    id: String,
    title: String,
    agency: String,
    office: String,
    kind: String,
    naics: String,
    set_aside: String,
    set_aside_label: String,
    state: String,
    deadline: String,
    link: String,
    description: String,
  )
}
