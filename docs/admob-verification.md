# Otoha Remote’s AdMob verification

## Finding on December 3, 2026

The signed-in AdMob app list shows Otoha Remote linked to Apple store ID `6841102676` with **Requires review** and **Limited ad serving**.
Its verification screen reported failure after a fresh check.
The Policy center showed no current issues and no disapproved apps.
Publisher verification is the outstanding step before Google starts the readiness review. [AdMob app list](https://admob.google.com/v2/apps/list) · [Google’s verification sequence](https://support.google.com/admob/answer/14538460)

The public listing, file, and production identifiers agree.
With the app newly released, delayed discovery or processing of the listing or file is the leading explanation.
That remains an inference.
AdMob displayed neither a fetched URL nor a timestamp or response from its crawler. [Apple listing](https://apps.apple.com/us/app/otoha-remote/id6841102676) · [Public seller file](https://otoharemote.com/app-ads.txt) · [AdMob crawl status fields](https://support.google.com/admob/answer/9788846)

## Release and app identity

Apple’s U.S. lookup for store ID `6841102676` returned Otoha Remote 2.10, bundle `com.zkatancik.otoha`, developer website `https://otoharemote.com/`, and a current-version release time of December 3, 2026 at 12:26 p.m. Central.
This timestamp describes Apple’s release.
Google’s records can update later. [Apple lookup](https://itunes.apple.com/lookup?id=6841102676&country=US&entity=software) · [Public listing](https://apps.apple.com/us/app/otoha-remote/id6841102676)

The U.S. store page’s **Developer Website** link points to the same domain.
Apple also returned the seller website when queried by bundle ID.
An unqualified lookup by numeric ID returned zero results during the check.
This difference between Apple lookup responses leaves Google’s choice of metadata source and ingestion time unknown. [Bundle lookup](https://itunes.apple.com/lookup?bundleId=com.zkatancik.otoha&country=us) · [Numeric lookup](https://itunes.apple.com/lookup?id=6841102676&country=us)

The compiled `Otoha.app/Info.plist` in the archived 2.10 (39) release contains the following identifiers.
The archive’s release receipt points to source commit `594040f`. [Build 39 release settings](https://github.com/zkatancik/Otoha/blob/594040fa35ca7131dfa14b5a5381c5fab51afde4/ios/Otoha.xcodeproj/project.pbxproj)

| Field | Archived value |
| --- | --- |
| App bundle | `com.zkatancik.otoha` |
| AdMob app | `ca-app-pub-1155808648953714~9773509580` |
| AdMob banner | `ca-app-pub-1155808648953714/3389219589` |

The signed-in AdMob dashboard showed one active banner, **Remote footer**, with the same full banner ID as the archive.
Otoha’s own overview counted **72 ad requests, 0 impressions, and a 0% match rate** over its displayed seven-day interval.
Google has therefore received requests associated with this app.
The aggregate gives no breakdown identifying build 39, the public release, or requests made after the store was linked. [Otoha in AdMob](https://admob.google.com/v2/apps/list)

## Website checks

The published file was 59 bytes including its final newline and matched the personalized line in the signed-in AdMob setup instructions.
Four tested user-agent strings received HTTP 200 on the canonical HTTPS URL with no redirect.
An HTTP request took one 302 redirect to that same HTTPS URL.
The site's `robots.txt` returned HTTP 404, so there was no published disallow rule at that path.
These are observations from the test connection.
A request using a crawler’s user-agent string cannot reproduce Google’s network origin. [Seller file](https://otoharemote.com/app-ads.txt) · [Robots endpoint](https://otoharemote.com/robots.txt) · [Google’s crawler checks](https://support.google.com/admob/answer/9679128)

```text
google.com, pub-1155808648953714, DIRECT, f08c47fec0942fa0
```

The host’s Worker log queries for the preceding 24 hours returned zero events, including when successful invocations were requested.
These logs provide no per-request evidence about Google or the responses served from the edge cache.

## What the crawler report can tell us

AdMob uses the developer website on Apple’s product page to locate the root-level `app-ads.txt` file.
Google says an unverified app or an app without a recent ad request can be absent from the crawl report.
The signed-in crawl table contained no row for Otoha and gave no last-crawled time.
Its absence leaves the last crawl time, hostname, and response unknown, even though the app overview has request data. [Google’s troubleshooting guide](https://support.google.com/admob/answer/9776740) · [Crawl status fields](https://support.google.com/admob/answer/9788846)

Verification authorizes the publisher to monetize the app.
The subsequent readiness review evaluates the app and its compliance with AdMob policies.
Google says the review starts when verification succeeds and typically takes another two to three days. [App verification](https://support.google.com/admob/answer/14538460) · [App readiness](https://support.google.com/admob/answer/10564477)

## Where build 39 requests banners

The app can open, show its directory, and handle setup without requesting a banner.
The release requests ads from the configured unit on an eligible remote screen after the user finishes the first layout, resolves the free/ad-free choice, and the available space fits the banner.
Lifetime Ad-Free, layout editing, the connection panel, and an unresolved infrared offer suppress that placement. [Release screen conditions](https://github.com/zkatancik/Otoha/blob/594040fa35ca7131dfa14b5a5381c5fab51afde4/ios/Otoha/RemoteView.swift#L138-L164)

On the free tier, the app waits for Google’s consent SDK to allow requests, starts Mobile Ads, and calls `BannerView.load` with the configured banner ID.
Declining Apple’s tracking prompt can still lead to an ad request if Google’s consent SDK permits it.
A purchase, an unresolved consent flow, or limited use of the remote can therefore explain sparse request data.
These source-level checks describe when a client may request inventory.
Google verifies publisher ownership against the store listing and website independently.
No live paid impression was exercised in this investigation. [Release banner implementation](https://github.com/zkatancik/Otoha/blob/594040fa35ca7131dfa14b5a5381c5fab51afde4/ios/Otoha/Advertising.swift) · [Google’s verification procedure](https://support.google.com/admob/answer/14538460)

## When to investigate further

Google asks publishers to allow at least 24 hours for the file status to update.
The store link was already saved when hourly monitoring was created at 10:29 p.m. Central on December 3.
By 10:30 p.m. Central on December 4, a full day will have elapsed since linking.
Google’s crawler guide separately says changes can take several days to appear in AdMob and occasionally up to a month for low-request sites. [Crawler troubleshooting](https://support.google.com/admob/answer/9679128)
When a crawl row appears, record its URL, time, and status details.
Compare the exact hostname and response with the developer website on Apple’s listing and the seller line in AdMob.
If verification succeeds, watch for **Getting ready**, followed by **Ready**. [Crawl timing and update request](https://support.google.com/admob/answer/9363762) · [Status definitions](https://support.google.com/admob/answer/10564477)

If repeated verification still fails after the listing and file have had time to propagate, retain the failed-check timestamp, linked store ID, AdMob app ID, public developer URL, seller line, HTTP responses, and any last-crawled details.
Google support can use those to identify which listing and file its verifier observed.
An HTTP check from a publisher’s network cannot establish what Google’s own crawler received. [AdMob troubleshooting and support](https://support.google.com/admob/answer/9776740)
