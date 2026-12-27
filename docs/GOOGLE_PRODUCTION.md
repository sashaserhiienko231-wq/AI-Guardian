# Google sign-in for everybody

Now the registration at Google is in the state **Testing**. It is meant for you and people you
know, and it is not a public sign-in. This page describes what a public one needs. Nothing of it
has been started: it needs your decision, a domain, and money.

## The three possible states

| | Testing (now) | Production without a verification | Production with a verification |
| --- | --- | --- | --- |
| Who can sign in | Listed test users, at most 100 | Anybody, but at most 100 new people in the whole life of the project | Everybody |
| Permission ends | After 7 days | No fixed time | No fixed time |
| Google warns at the sign-in | Yes | Yes, "Google hasn't verified this app" | No |
| Costs | None | None | A domain, and a security assessment every year |

Google asks for no verification for
[personal use](https://developers.google.com/identity/protocols/oauth2/production-readiness/restricted-scope-verification)
by a few people whom you know personally. For a family or some friends, the second column is
therefore enough: **Audience**, then **Publish app**. It ends the weekly sign-in. The limit of
100 people cannot be reset.

## Why a verification is expensive here

AI Guardian asks for `gmail.readonly`. This is a
[restricted permission](https://developers.google.com/workspace/gmail/api/auth/scopes), and the mail
passes through a server. For such applications Google requires a security assessment (CASA) by an
approved company, at least every 12 months. The company sets the price.

## Steps for a verification

1. **Own domain**, for example `guardian.example.com`, confirmed in Google Search Console. An
   address that ends with `run.app` belongs to Google and cannot be confirmed as yours.
2. **Home page** on this domain that explains the application, and a **privacy policy** on the same
   domain. [Privacy policy](PRIVACY_POLICY.md) is the starting point. It has to name what is read
   from Gmail, what is kept, for how long, who receives it, and how to delete it.
3. **Limited use**: the policy has to say that the use of data from Gmail follows the
   [Google API Services User Data Policy](https://developers.google.com/terms/api-services-user-data-policy).
   Mail must not be used for advertising or to train general AI models. For this reason the server
   then needs a paid plan of Gemini, or no explanations of mail at all.
4. **Branding** in the Google Auth Platform: name, logo, address for questions, home page, policy,
   and the confirmed domain.
5. **Reason for the permission**: why the application cannot work with less. `gmail.metadata` does
   not contain the text of messages, and without the text the links in them cannot be checked.
6. **Video** of the whole sign-in and of what the application does with the mail.
7. **Publish app**, then **Prepare for verification**. Answer the questions of Google by e-mail.
8. **Security assessment** by one of the companies that Google names, repeated every year.

Before the first step, the server also needs an own registration of its new address as redirect
address, and the terms of every service for commercial use: Google Safe Browsing and the list of
Phishing Army are free only for non-commercial purposes.
