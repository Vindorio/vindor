-- Made after the rows are in: loading into indexed tables is slower.
--
-- An index that skips rows (`where x <> ''`) is only used by a query that
-- says the same thing, so the ones here cover every row unless the skipped
-- value is most of the table.
create index awards_recipient on awards (recipient_uei, last_action_date);
create index awards_office on awards (office_code, recipient_uei, start_date);
create index awards_naics4 on awards (substr(naics, 1, 4), last_action_date);
create index awards_text on awards (text_id) where text_id is not null;
create index sub_awards_prime on sub_awards (prime_uei);
create index sub_awards_naics4 on sub_awards (substr(naics, 1, 4));
create index sub_edges_award on sub_edges (award);
create index sub_edges_sub on sub_edges (sub_uei, action_date);
create index sub_edges_text on sub_edges (text_id) where text_id is not null;
create index companies_parent on companies (parent_uei) where parent_uei <> '';
create index mentor_agreements_mentor on mentor_agreements (mentor_uei);
create index mentor_agreements_protege on mentor_agreements (protege_uei);
