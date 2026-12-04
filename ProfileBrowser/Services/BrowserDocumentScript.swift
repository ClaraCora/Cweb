import Foundation

enum BrowserDocumentScript {
    static let identity = """
    (() => {
        window.__cwebDocumentID = window.crypto?.randomUUID?.() || String(Date.now()) + Math.random();
    })();
    """

    // WebKit chooses its keyboard when editing begins. Capture the first tap,
    // including taps on labels, without focusing the field or changing its value.
    static let manualCaptchaKeyboard = #"""
    (() => {
        const originalModes = new WeakMap();
        const sheAPI = ['sheapi.cc', 'cf.sheapi.cc', 'www.sheapi.cc'].includes(location.hostname);
        const digitsPattern = /^\^?(?:\\d|\[0-9\])(?:[+*]|\{\d+(?:,\d*)?\})?\$?$/;
        const fieldText = (field, attribute) => (field.getAttribute(attribute) || '').split(/\s+/)
            .map(id => field.getRootNode().getElementById?.(id)?.textContent || '').join(' ');

        function needsNumberPad(field) {
            if (field.type !== 'text' || field.readOnly || field.disabled) return false;
            const purpose = field.autocomplete.toLowerCase();
            if (purpose && !['off', 'on', 'one-time-code'].includes(purpose)) return false;
            const hint = [field.placeholder, field.getAttribute('aria-label'), field.title,
                ...Array.from(field.labels || [], label => label.textContent),
                fieldText(field, 'aria-labelledby'), fieldText(field, 'aria-describedby')].join(' ');
            if (/字母|大小写|alphabet|letters?|alphanumeric|case.sensitive/i.test(hint)) return false;
            const identity = [hint, field.name, field.id, purpose].join(' ');
            if (!/验证码|驗證碼|captcha|verification[\s_-]*code|one.time.code|\botp\b/i.test(identity)) return false;
            if (field.pattern) return digitsPattern.test(field.pattern);
            if (/数字|數字|\bdigits?\b|\bnumeric\b/i.test(hint)) return true;

            // SheAPI's shared image challenge uses translated labels and defaults
            // to inputmode="text", even when it expects digits.
            if (!sheAPI || !/验证码|驗證碼|captcha/i.test(hint)) return false;
            const challengeControl = 'img[alt="验证码图片"],img[alt="驗證碼圖片"],img[alt="Captcha image" i],'
                + 'button[aria-label="刷新验证码"],button[aria-label="刷新驗證碼"],button[aria-label="Refresh captcha" i]';
            let container = field.parentElement;
            for (let depth = 0; depth < 3 && container && container !== document.body; depth++) {
                if (container.querySelector(challengeControl)) return true;
                container = container.parentElement;
            }
            return false;
        }

        function prepare(event) {
            const target = event.composedPath()[0];
            const field = target instanceof HTMLInputElement ? target : target.closest?.('label')?.control;
            if (!(field instanceof HTMLInputElement)) return;
            const ownsHint = originalModes.has(field) && field.inputMode === 'numeric';
            if (!ownsHint) originalModes.delete(field);
            if (!ownsHint && field.inputMode && field.inputMode !== 'text') return;
            if (needsNumberPad(field)) {
                if (!ownsHint) {
                    originalModes.set(field, field.getAttribute('inputmode'));
                    field.inputMode = 'numeric';
                }
            } else if (ownsHint) {
                const original = originalModes.get(field);
                if (original === null) field.removeAttribute('inputmode');
                else field.setAttribute('inputmode', original);
                originalModes.delete(field);
            }
        }
        document.addEventListener('pointerdown', prepare, true);
        document.addEventListener('focus', prepare, true);
    })();
    """#

    static func observer(runToken: String, rules: [WebsiteRule]) -> String {
        let token = String(data: try! JSONEncoder().encode(runToken), encoding: .utf8)!
        let rulesJSON = String(data: (try? JSONEncoder().encode(rules)) ?? Data("[]".utf8), encoding: .utf8)!
        return """
        (() => {
            const normalizeHost = value => String(value || '').trim().toLowerCase().replace(/\\.+$/, '');
            const siteHost = value => {
                const host = normalizeHost(value);
                const labels = host.split('.').filter(Boolean);
                if (labels.length < 2) return host;
                const suffix = labels.slice(-2).join('.');
                const commonTwoLabelSuffixes = new Set(['co.uk', 'org.uk', 'ac.uk', 'gov.uk', 'com.au', 'net.au', 'org.au', 'co.jp', 'com.cn', 'net.cn', 'org.cn']);
                return labels.slice(-(commonTwoLabelSuffixes.has(suffix) ? 3 : 2)).join('.');
            };
            const rule = (\(rulesJSON)).find(r => siteHost(r.host) === siteHost(location.hostname)) || {};
            const selector = rule.balanceSelector || '[data-account-balance],[data-testid="account-balance"],.dashboard-stat-value,.semi-statistic-content,.ant-statistic-content,div.font-mono.tabular-nums';
            let previous, timer;
            const state = n => {
                const style = getComputedStyle(n);
                return n.textContent + ':' + Boolean(n.closest('[aria-busy="true"],[data-loading="true"],[role="progressbar"],[hidden],[aria-hidden="true"]'))
                    + ':' + n.getClientRects().length + ':' + style.display + ':' + style.visibility;
            };
            const check = () => {
                let signature;
                try {
                    signature = location.href + '|' + [...document.querySelectorAll(selector)].slice(0,100)
                        .map(state).join('|');
                    if (rule.balanceReadySelector) signature += '|ready:' + [...document.querySelectorAll(rule.balanceReadySelector)].map(state).join('|');
                }
                catch (_) { return; }
                if (signature === previous) return;
                previous = signature;
                window.webkit?.messageHandlers?.cwebAutomation?.postMessage({
                    type: 'balanceChanged', runToken: \(token), documentID: window.__cwebDocumentID
                });
            };
            new MutationObserver(() => {
                if (timer) return;
                timer = setTimeout(() => { timer = undefined; check(); }, 120);
            })
                .observe(document.documentElement, {childList:true, subtree:true, characterData:true, attributes:true});
            check();
        })();
        """
    }
}
