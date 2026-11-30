from html import escape
from urllib.parse import quote


def render(card, invitation_id, images, origin):
    def copy_button(value, label):
        return f'<button type="button" data-copy="{escape(value)}" hidden>{label}</button>'

    names = f"{escape(card['first'])} <span>&amp;</span> {escape(card['second'])}"
    location = quote(f"{card['address']} {card['venue']}", safe="")
    stamp = card["when"]
    photos = "".join(
        f'<img src="/i/{invitation_id}/p/{i}" alt="예식 사진 {i + 1}" '
        f'width="{width}" height="{height}" {"loading=lazy" if i else ""}>'
        for i, (width, height) in enumerate(images)
    )
    reply = ""
    if card["phone"]:
        phone = escape(card["phone"])
        reply = f'<div class="actions"><a href="sms:{phone}">문자로 답하기</a><a href="tel:{phone}">전화하기</a></div>'
    gifts = ""
    if card["account"]:
        gifts = f"""
        <details><summary>축의 계좌 안내</summary>
        <p class="text">{escape(card['account'])}</p>
        {copy_button(card['account'], '계좌 안내 복사')}
        </details>"""
    return f"""<!doctype html>
<html lang="ko">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<meta name="robots" content="noindex, nofollow, noarchive, nosnippet">
<meta property="og:title" content="결혼식에 초대합니다">
<meta property="og:description" content="보내드린 링크에서 예식 안내를 확인하세요.">
<meta property="og:image" content="{escape(origin)}/assets/cover.svg">
<title>결혼식에 초대합니다</title>
<link rel="stylesheet" href="/assets/guest.css">
<script src="/assets/guest.js" defer></script>
</head>
<body><main>
<header><p class="kicker">결혼식 초대장</p>
<h1>{names}</h1>
<p class="when"><time datetime="{stamp}+09:00">{stamp[:10].replace('-', '. ')} · {stamp[11:]} (한국 시간)</time></p></header>
{f'<div class="photos">{photos}</div>' if photos else ''}
<section aria-labelledby="greeting"><h2 id="greeting">초대합니다</h2>
<p class="text">{escape(card['greeting'])}</p></section>
<section aria-labelledby="venue"><h2 id="venue">오시는 길</h2>
<p class="venue">{escape(card['venue'])}</p><p class="text">{escape(card['address'])}</p>
<div class="actions">
<a href="https://map.kakao.com/link/search/{location}">카카오맵</a>
<a href="https://map.naver.com/p/search/{location}">네이버 지도</a>
{copy_button(card['address'], '주소 복사')}
</div></section>
<section aria-labelledby="reply"><h2 id="reply">참석 회신</h2>
<p>청첩장을 받으신 카카오톡 대화에 직접 답장하거나, 부부에게 문자로 알려 주세요.
이 페이지는 참석 여부나 연락처를 받지 않아요.</p>{reply}</section>
{f'<section aria-label="마음 전하기"><p>함께해 주시고 축하해 주시는 것만으로도 감사합니다.</p>{gifts}</section>' if gifts else ''}
<p id="copy-status" role="status"></p>
</main></body></html>""".encode()
