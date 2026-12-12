-- Made after the rows are in: loading into indexed tables is slower.
create index awards_recipient on awards (recipient_uei) where recipient_uei <> '';
create index awards_office on awards (office_code) where office_code <> '';
create index awards_piid on awards (piid);
create index awards_parent_piid on awards (parent_piid) where parent_piid <> '';
create index awards_solicitation on awards (solicitation_id) where solicitation_id <> '';
create index awards_naics4 on awards (substr(naics, 1, 4), last_action_date);
create index awards_end on awards (current_end_date) where current_end_date <> '';
create index awards_text on awards (text_id) where text_id is not null;
create index sub_awards_prime on sub_awards (prime_uei) where prime_uei <> '';
create index sub_awards_naics4 on sub_awards (substr(naics, 1, 4));
create index sub_edges_award on sub_edges (award);
create index sub_edges_sub on sub_edges (sub_uei) where sub_uei <> '';
create index sub_edges_text on sub_edges (text_id) where text_id is not null;
create index mentor_agreements_mentor on mentor_agreements (mentor_uei);
create index mentor_agreements_protege on mentor_agreements (protege_uei);
