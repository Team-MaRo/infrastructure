# mailomat.swiss sends mail for these domains (smarthost, see "Sending through mailomat" in the
# README). Its records sit on a subdomain, mailomat.<domain>, so the apex's MX stays free for the
# domain's own mail service; the subdomain is the return path for bounces (SPF, MX) and the DKIM
# domain. A new sending domain is one entry here, with the DKIM key mailomat shows.
locals {
  mailomat_domains = {
    # The apex receives mail at Microsoft 365.
    "arepazo.ch" = {
      dkim = "MIIBIjANBgkqhkiG9w0BAQEFAAOCAQ8AMIIBCgKCAQEAxhson0MAo/IxeoW49FHmDz7fiOIg39IOHHMQLhNOXLo7LEvzxt9vibX5U06IDEU9+RNuJoeEt06qkZcvh+zamCGCmzzeRtrZRYWa5jCDLxXywIL3fdO38LTBvVPvkpiCPEFXT3v6dWtmJ2FTkaF55tTpk4WzQYz0yE+hvQks4QFG5uZ2TiwhSUbZctBjt8HD8Doyme1GTZvFe2eIX7hGc212v3ALMpWj/26thwewCz//mkTOL3cwbpSHE2mGSEDOgyoiC/NkmWpN+ISJC3RCeezfFvUyv2LaHFrJzw2D5nhlKtCt/e+tzSPC55Nfk3HgBmgklz0jXxHpjmwFc9JwSQIDAQAB"
    }
    # The apex receives mail at addy.
    "d3strukt0r.dev" = {
      comment = "mailomat"
      dkim    = "MIIBIjANBgkqhkiG9w0BAQEFAAOCAQ8AMIIBCgKCAQEA3LbxAfchqUME2RP3iZMnZCn5bntV90LX3NVg62+cP0HFLY4L2Ewaz3jBI6uPQE6Rg/H54LoBa4vMaPcfBKk2PPra/cdDaTOYuy85oNBaEDLJjAZWsGGzgdjFm6npYr30rio4C1O0UkSYuspr8YMm8t5gsc4PByGfhJSSFYC7I90HEQ1yy+dOCTGrFKBGz2OHYC7vpVVjl/wDN5X/RD2fxol2O/rqGBrVKDtOSX3G/Z6sWPLni48+T2GTLtOpbFxKzG/T0TmjIUCjCtcUhjgZx0Gp1UXsRUnKWbIOJFXfddUs/rc9OlCp0W8DWEi9EmXDsT2DGeoIe3fpTMsg/VJ2HwIDAQAB"
    }
    # The apex receives mail at addy.
    "robines.space" = {
      dkim = "MIIBIjANBgkqhkiG9w0BAQEFAAOCAQ8AMIIBCgKCAQEAig0FbaLqQGVytHlrAD23vUM+CsIvrckVBCa+CAVqSO9Hntu2zvv3/OR0s8vesqU54QPoXB6/TRo2mudRZMT/rvlmh6MeqI2Mc4XxZYZ8EUHUFMwBUmX5HUgDAxvyRN+QXFIxTYMNfaL5N2TH6UUv+vfdof+SPrS2ICekMv3mUwFEV5PJRVbSHLPnXiM8H2r+NCv2jP+8qhWUX0BIF14jJ+ZzLF420kEAt85uv2yGDXIQ7HKJHwk6UTCymO5V55xpLKtrjhNhe9MofGEDqMtuTvOgK4fvpsHA6GH3cqo7BaLxfjdQbg/hAtz6UdiKwvx2vY64as8vnp7zxCp/8RIpbwIDAQAB"
    }
    # The domain receives no mail yet; the subdomain keeps an MX on the apex free for a mail
    # service of its own.
    "wundexpertinplus.com" = {
      dkim = "MIIBIjANBgkqhkiG9w0BAQEFAAOCAQ8AMIIBCgKCAQEArDuGM3tO1/0YkYwzZ8lGiX9a62hv2GPwLEJfHce9J+PA0UnagPsU4pCcPAz+I+AGgWW2QQtYcSKwek0MjbydR9Dn/sXUwiuQUa3hsNKSmzC8VsUOqmKaFJMG5DvZ1w59NuJaLwnLcEgZ/99GMP2Y7+nyk5y5jzI3LfoD1/4JT412/dZhZcJpQ0qc69ybctZE8f2vNXb7MjXJ+KUYJ1C3bXlnlomZ7su+UEnCOne+D0gIoKVvT9vydHDfb3sTXkX3l5AnzJCvHJzLQ52ujm8f4Rs2IhmdyLRJ7BsqSiL8wQyxTSmRsShEKn3jUDXAtZ24e2H4oKf/wVqbtVxJ/fF7NwIDAQAB"
    }
  }

  mailomat_records = merge([
    for domain, d in local.mailomat_domains : {
      "${domain} spf" = {
        zone     = domain
        comment  = lookup(d, "comment", null)
        content  = "\"v=spf1 include:mailomat.cloud -all\""
        name     = "mailomat.${domain}"
        priority = null
        type     = "TXT"
      }
      "${domain} dkim" = {
        zone     = domain
        comment  = lookup(d, "comment", null)
        content  = join(" ", [for chunk in regexall(".{1,255}", "v=DKIM1; k=rsa; p=${d.dkim}") : "\"${chunk}\""])
        name     = "mom1._domainkey.mailomat.${domain}"
        priority = null
        type     = "TXT"
      }
      "${domain} mx" = {
        zone     = domain
        comment  = lookup(d, "comment", null)
        content  = "mx.mailomat.cloud"
        name     = "mailomat.${domain}"
        priority = 10
        type     = "MX"
      }
    }
  ]...)
}

resource "cloudflare_dns_record" "mailomat_personal" {
  for_each = { for key, r in local.mailomat_records : key => r if local.zones[r.zone].account == "personal" }
  provider = cloudflare.personal

  comment  = each.value.comment
  content  = each.value.content
  name     = each.value.name
  priority = each.value.priority
  ttl      = 1
  type     = each.value.type
  zone_id  = local.zone_ids[each.value.zone]
}

resource "cloudflare_dns_record" "mailomat_arepazo" {
  for_each = { for key, r in local.mailomat_records : key => r if local.zones[r.zone].account == "arepazo" }
  provider = cloudflare.arepazo

  comment  = each.value.comment
  content  = each.value.content
  name     = each.value.name
  priority = each.value.priority
  ttl      = 1
  type     = each.value.type
  zone_id  = local.zone_ids[each.value.zone]
}
