param(
    [Parameter(Mandatory)][string]$Output
)

$ErrorActionPreference = 'Stop'
$policy = [IO.File]::ReadAllText((Join-Path $PSScriptRoot 'nginx.conf'))
$scriptRule = "https://accounts.google.com; style-src"
$formRule = "form-action 'self'; frame-ancestors"
if ([regex]::Matches($policy, [regex]::Escape($scriptRule)).Count -ne 4 -or
    [regex]::Matches($policy, [regex]::Escape($formRule)).Count -ne 4) {
    throw 'The baseline CSP changed. Review the rendered policy before deployment.'
}
# sendDefault submits to the picker, which redirects signed-out visitors to the Kakao sign-in page.
$policy = $policy.Replace($scriptRule, 'https://accounts.google.com https://t1.kakaocdn.net/kakao_js_sdk/2.8.5/kakao.min.js; style-src')
$policy = $policy.Replace($formRule, "form-action 'self' https://sharer.kakao.com/picker/link https://accounts.kakao.com/login; frame-ancestors")
[IO.File]::WriteAllText($ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Output), $policy)
