# Records that moved into the shared definitions (records_mailomat.tf, records_addy.tf,
# records_no_mail.tf, records_cluster_apex.tf). These move entries in the state only; no API call
# is made for them.
#
# Kept rather than deleted after the apply, so any state copy still holding the old addresses
# migrates the same way.

moved {
  from = cloudflare_dns_record.arepazo_ch_txt_mailomat
  to   = cloudflare_dns_record.mailomat_arepazo["arepazo.ch spf"]
}

moved {
  from = cloudflare_dns_record.arepazo_ch_txt_mom1_domainkey_mailomat
  to   = cloudflare_dns_record.mailomat_arepazo["arepazo.ch dkim"]
}

moved {
  from = cloudflare_dns_record.arepazo_ch_mx_mailomat
  to   = cloudflare_dns_record.mailomat_arepazo["arepazo.ch mx"]
}

moved {
  from = cloudflare_dns_record.d3strukt0r_dev_txt_mailomat
  to   = cloudflare_dns_record.mailomat_personal["d3strukt0r.dev spf"]
}

moved {
  from = cloudflare_dns_record.d3strukt0r_dev_txt_mom1_domainkey_mailomat
  to   = cloudflare_dns_record.mailomat_personal["d3strukt0r.dev dkim"]
}

moved {
  from = cloudflare_dns_record.d3strukt0r_dev_mx_mailomat
  to   = cloudflare_dns_record.mailomat_personal["d3strukt0r.dev mx"]
}

moved {
  from = cloudflare_dns_record.robines_space_txt_mailomat
  to   = cloudflare_dns_record.mailomat_personal["robines.space spf"]
}

moved {
  from = cloudflare_dns_record.robines_space_txt_mom1_domainkey_mailomat
  to   = cloudflare_dns_record.mailomat_personal["robines.space dkim"]
}

moved {
  from = cloudflare_dns_record.robines_space_mx_mailomat
  to   = cloudflare_dns_record.mailomat_personal["robines.space mx"]
}

moved {
  from = cloudflare_dns_record.wundexpertinplus_com_txt_mailomat
  to   = cloudflare_dns_record.mailomat_personal["wundexpertinplus.com spf"]
}

moved {
  from = cloudflare_dns_record.wundexpertinplus_com_txt_mom1_domainkey_mailomat
  to   = cloudflare_dns_record.mailomat_personal["wundexpertinplus.com dkim"]
}

moved {
  from = cloudflare_dns_record.wundexpertinplus_com_mx_mailomat
  to   = cloudflare_dns_record.mailomat_personal["wundexpertinplus.com mx"]
}

moved {
  from = cloudflare_dns_record.d3st_dev_cname_dk1_domainkey
  to   = cloudflare_dns_record.addy["d3st.dev dk1"]
}

moved {
  from = cloudflare_dns_record.d3st_dev_cname_dk2_domainkey
  to   = cloudflare_dns_record.addy["d3st.dev dk2"]
}

moved {
  from = cloudflare_dns_record.d3st_dev_mx_apex
  to   = cloudflare_dns_record.addy["d3st.dev mx2"]
}

moved {
  from = cloudflare_dns_record.d3st_dev_mx_apex_2
  to   = cloudflare_dns_record.addy["d3st.dev mx"]
}

moved {
  from = cloudflare_dns_record.d3st_dev_txt_apex_3
  to   = cloudflare_dns_record.addy["d3st.dev spf"]
}

moved {
  from = cloudflare_dns_record.d3st_dev_txt_apex_2
  to   = cloudflare_dns_record.addy["d3st.dev verify"]
}

moved {
  from = cloudflare_dns_record.d3st_org_cname_dk1_domainkey
  to   = cloudflare_dns_record.addy["d3st.org dk1"]
}

moved {
  from = cloudflare_dns_record.d3st_org_cname_dk2_domainkey
  to   = cloudflare_dns_record.addy["d3st.org dk2"]
}

moved {
  from = cloudflare_dns_record.d3st_org_mx_apex
  to   = cloudflare_dns_record.addy["d3st.org mx2"]
}

moved {
  from = cloudflare_dns_record.d3st_org_mx_apex_2
  to   = cloudflare_dns_record.addy["d3st.org mx"]
}

moved {
  from = cloudflare_dns_record.d3st_org_txt_apex_2
  to   = cloudflare_dns_record.addy["d3st.org spf"]
}

moved {
  from = cloudflare_dns_record.d3st_org_txt_apex_3
  to   = cloudflare_dns_record.addy["d3st.org verify"]
}

moved {
  from = cloudflare_dns_record.d3strukt0r_dev_cname_dk1_domainkey
  to   = cloudflare_dns_record.addy["d3strukt0r.dev dk1"]
}

moved {
  from = cloudflare_dns_record.d3strukt0r_dev_cname_dk2_domainkey
  to   = cloudflare_dns_record.addy["d3strukt0r.dev dk2"]
}

moved {
  from = cloudflare_dns_record.d3strukt0r_dev_mx_apex
  to   = cloudflare_dns_record.addy["d3strukt0r.dev mx2"]
}

moved {
  from = cloudflare_dns_record.d3strukt0r_dev_mx_apex_2
  to   = cloudflare_dns_record.addy["d3strukt0r.dev mx"]
}

moved {
  from = cloudflare_dns_record.d3strukt0r_dev_txt_apex_2
  to   = cloudflare_dns_record.addy["d3strukt0r.dev spf"]
}

moved {
  from = cloudflare_dns_record.d3strukt0r_dev_txt_apex_4
  to   = cloudflare_dns_record.addy["d3strukt0r.dev verify"]
}

moved {
  from = cloudflare_dns_record.robines_space_cname_dk1_domainkey
  to   = cloudflare_dns_record.addy["robines.space dk1"]
}

moved {
  from = cloudflare_dns_record.robines_space_cname_dk2_domainkey
  to   = cloudflare_dns_record.addy["robines.space dk2"]
}

moved {
  from = cloudflare_dns_record.robines_space_mx_apex
  to   = cloudflare_dns_record.addy["robines.space mx2"]
}

moved {
  from = cloudflare_dns_record.robines_space_mx_apex_2
  to   = cloudflare_dns_record.addy["robines.space mx"]
}

moved {
  from = cloudflare_dns_record.robines_space_txt_apex_2
  to   = cloudflare_dns_record.addy["robines.space spf"]
}

moved {
  from = cloudflare_dns_record.robines_space_txt_apex_3
  to   = cloudflare_dns_record.addy["robines.space verify"]
}

moved {
  from = cloudflare_dns_record.rubyn_li_cname_dk1_domainkey
  to   = cloudflare_dns_record.addy["rubyn.li dk1"]
}

moved {
  from = cloudflare_dns_record.rubyn_li_cname_dk2_domainkey
  to   = cloudflare_dns_record.addy["rubyn.li dk2"]
}

moved {
  from = cloudflare_dns_record.rubyn_li_mx_apex
  to   = cloudflare_dns_record.addy["rubyn.li mx2"]
}

moved {
  from = cloudflare_dns_record.rubyn_li_mx_apex_2
  to   = cloudflare_dns_record.addy["rubyn.li mx"]
}

moved {
  from = cloudflare_dns_record.rubyn_li_txt_apex
  to   = cloudflare_dns_record.addy["rubyn.li spf"]
}

moved {
  from = cloudflare_dns_record.rubyn_li_txt_apex_2
  to   = cloudflare_dns_record.addy["rubyn.li verify"]
}

moved {
  from = cloudflare_dns_record.wundexpertinplus_ch_mx_apex
  to   = cloudflare_dns_record.no_mail["wundexpertinplus.ch mx"]
}

moved {
  from = cloudflare_dns_record.wundexpertinplus_ch_txt_apex
  to   = cloudflare_dns_record.no_mail["wundexpertinplus.ch spf"]
}

moved {
  from = cloudflare_dns_record.wundexpertinplus_ch_txt_dmarc
  to   = cloudflare_dns_record.no_mail["wundexpertinplus.ch dmarc"]
}

moved {
  from = cloudflare_dns_record.wundexpertinplus_ch_cname_apex
  to   = cloudflare_dns_record.cluster_apex["wundexpertinplus.ch apex"]
}

moved {
  from = cloudflare_dns_record.wundexpertinplus_ch_cname_www
  to   = cloudflare_dns_record.cluster_apex["wundexpertinplus.ch www"]
}

moved {
  from = cloudflare_dns_record.wundexpertin_bl_ch_mx_apex
  to   = cloudflare_dns_record.no_mail["wundexpertin-bl.ch mx"]
}

moved {
  from = cloudflare_dns_record.wundexpertin_bl_ch_txt_apex
  to   = cloudflare_dns_record.no_mail["wundexpertin-bl.ch spf"]
}

moved {
  from = cloudflare_dns_record.wundexpertin_bl_ch_txt_dmarc
  to   = cloudflare_dns_record.no_mail["wundexpertin-bl.ch dmarc"]
}

moved {
  from = cloudflare_dns_record.wundexpertin_bl_ch_cname_apex
  to   = cloudflare_dns_record.cluster_apex["wundexpertin-bl.ch apex"]
}

moved {
  from = cloudflare_dns_record.wundexpertin_bl_ch_cname_www
  to   = cloudflare_dns_record.cluster_apex["wundexpertin-bl.ch www"]
}

moved {
  from = cloudflare_dns_record.d3st_dev_cname_apex
  to   = cloudflare_dns_record.cluster_apex["d3st.dev apex"]
}

moved {
  from = cloudflare_dns_record.d3st_dev_cname_wildcard
  to   = cloudflare_dns_record.cluster_apex["d3st.dev wildcard"]
}

moved {
  from = cloudflare_dns_record.d3st_org_cname_apex
  to   = cloudflare_dns_record.cluster_apex["d3st.org apex"]
}

moved {
  from = cloudflare_dns_record.d3st_org_cname_wildcard
  to   = cloudflare_dns_record.cluster_apex["d3st.org wildcard"]
}

moved {
  from = cloudflare_dns_record.d3strukt0r_me_cname_apex
  to   = cloudflare_dns_record.cluster_apex["d3strukt0r.me apex"]
}

moved {
  from = cloudflare_dns_record.d3strukt0r_me_cname_wildcard
  to   = cloudflare_dns_record.cluster_apex["d3strukt0r.me wildcard"]
}

moved {
  from = cloudflare_dns_record.manuele_vaccari_ch_cname_apex
  to   = cloudflare_dns_record.cluster_apex["manuele-vaccari.ch apex"]
}

moved {
  from = cloudflare_dns_record.manuele_vaccari_ch_cname_wildcard
  to   = cloudflare_dns_record.cluster_apex["manuele-vaccari.ch wildcard"]
}

moved {
  from = cloudflare_dns_record.manuele_robine_wedding_cname_apex
  to   = cloudflare_dns_record.cluster_apex["manuele-robine.wedding apex"]
}

moved {
  from = cloudflare_dns_record.manuele_robine_wedding_cname_wildcard
  to   = cloudflare_dns_record.cluster_apex["manuele-robine.wedding wildcard"]
}

# The wedding's www. came through its wildcard until 2026-12-08, when the wildcards went
# (records_cluster_apex.tf); the record became www itself, renamed in place.
moved {
  from = cloudflare_dns_record.cluster_apex["manuele-robine.wedding wildcard"]
  to   = cloudflare_dns_record.cluster_apex["manuele-robine.wedding www"]
}

# sponte.me's SPF record ("v=spf1 -all") became addy's when the domain started receiving mail
# through addy on 2026-12-10: one SPF record per name, changed in place rather than replaced.
moved {
  from = cloudflare_dns_record.sponte_me_txt_apex
  to   = cloudflare_dns_record.addy["sponte.me spf"]
}
