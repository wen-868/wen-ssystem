<template>
    <div class="zx-startup-shell" ref="shellRef">
        <svg style="position:absolute;width:0;height:0;overflow:hidden" aria-hidden="true">
            <defs>
                <filter id="noiseFilter">
                    <feTurbulence type="fractalNoise" baseFrequency="0.75" numOctaves="4" stitchTiles="stitch" result="noise">
                    </feTurbulence>
                    <feColorMatrix type="saturate" values="0" in="noise">
                    </feColorMatrix>
                </filter>
            </defs>
        </svg>
        <div class="splash-bg" id="splashBg">
            <div class="core-glow">
            </div>
            <div class="bg-glow-3">
            </div>
            <div class="bg-glow-4">
            </div>
        </div>
        <div class="splash-noise" id="splashNoise">
            <svg aria-hidden="true">
                <rect width="100%" height="100%" filter="url(#noiseFilter)">
                </rect>
            </svg>
        </div>
        <div class="splash-particles" id="splashParticles">
            <div v-for="p in particles" :key="p.id" class="particle" :style="p.style"></div>
        </div>
        <div class="splash-container" id="splashContainer">
            <div class="anim-phase" id="animPhase">
                <div class="brand-logo-wrap" id="brandLogoWrap">
                    <div class="logo-stage" id="logoStage">
                        <svg class="logo-svg" viewBox="0 0 556 392" preserveAspectRatio="xMidYMid meet" xmlns="http://www.w3.org/2000/svg">
                            <g transform="translate(0.000000,392.000000) scale(0.100000,-0.100000)" fill="#22289a" stroke="#6366f1" stroke-width="110" stroke-linejoin="round" stroke-linecap="round">
                                <path
                                    class="stroke-path" data-i="0" pathLength="1" d="M600 3781 c-19 -10 -47 -36 -63 -57 -26 -37 -113 -312 -328 -1029
-33 -110 -67 -218 -75 -240 -28 -79 -37 -75 176 -75 206 0 228 4 288 55 47 39
58 66 128 303 35 117 73 231 86 254 13 23 43 56 66 73 44 30 44 30 365 33 379
4 404 1 475 -64 56 -50 88 -109 98 -181 6 -50 6 -50 53 -32 71 26 202 49 328
56 111 6 111 6 106 42 -12 89 -37 164 -85 261 -44 88 -66 118 -143 196 -78 79
-103 98 -186 138 -147 71 -181 76 -577 76 -343 0 -343 0 -337 23 4 12 14 45
22 72 8 28 19 60 24 73 5 13 9 27 9 32 0 6 -79 10 -198 10 -173 0 -202 -2
-232 -19z"
                                >
                                </path>
                                <path
                                    class="stroke-path" data-i="1" pathLength="1" d="M3445 3687 l-60 -112 -517 -3 c-517 -2 -517 -2 -512 -35 31 -188 132
-359 244 -411 42 -20 60 -21 272 -19 228 3 228 3 200 -35 -71 -98 -156 -204
-220 -277 -71 -80 -71 -80 -24 -109 165 -103 325 -141 410 -97 69 36 226 218
363 423 l59 87 747 3 c748 3 748 3 805 31 70 34 118 89 162 182 35 73 66 182
66 228 0 27 0 27 -755 27 l-755 0 55 110 c30 60 55 112 55 115 0 3 -120 5
-267 5 l-268 0 -60 -113z"
                                >
                                </path>
                                <path
                                    class="stroke-path" data-i="2" pathLength="1" d="M3830 2685 l0 -225 -68 0 c-38 0 -135 -14 -218 -31 -133 -28 -162
-31 -264 -26 -63 3 -144 13 -180 23 -70 18 -230 81 -350 137 -474 220 -942
151 -1293 -192 -195 -190 -297 -407 -297 -632 0 -158 41 -260 144 -357 134
-127 317 -153 461 -66 l56 33 -3 -262 c-3 -298 -8 -317 -88 -397 -82 -82 -96
-85 -415 -85 -280 0 -280 0 -330 27 -64 34 -110 79 -143 143 -27 50 -27 50
-27 360 0 303 1 311 23 352 32 61 75 107 119 127 38 17 38 17 35 131 -4 136
17 237 75 355 21 41 39 79 41 83 6 13 -114 -2 -197 -24 -84 -22 -194 -75 -262
-125 -68 -50 -182 -174 -221 -241 -45 -76 -83 -172 -98 -248 -8 -40 -13 -174
-13 -405 0 -321 2 -351 21 -425 76 -284 305 -515 580 -586 66 -17 111 -19 386
-19 327 0 381 6 497 49 174 66 348 236 434 425 67 147 68 153 72 663 5 514 1
563 -49 663 -45 88 -97 125 -178 125 -82 0 -104 -19 -166 -144 -91 -184 -153
-250 -242 -259 -44 -4 -51 -1 -85 31 -65 61 -51 169 43 309 84 129 202 224
340 277 209 80 386 64 668 -60 241 -106 349 -149 419 -165 54 -13 143 -17 421
-21 l352 -5 0 -184 0 -184 -555 0 -555 0 0 -230 0 -230 555 0 555 0 2 -217 c3
-218 3 -218 38 -217 19 1 135 2 258 3 l222 1 0 215 0 215 398 0 c396 0 397 0
447 24 125 59 195 186 195 359 l0 77 -520 0 -520 0 0 185 0 185 268 0 c269 0
269 0 330 30 33 17 77 49 97 72 64 70 105 192 105 310 0 48 0 48 -400 48
l-400 0 0 225 0 225 -260 0 -260 0 0 -225z"
                                >
                                </path>
                                <path
                                    class="stroke-path" data-i="3" pathLength="1" d="M2573 569 c-87 -17 -129 -55 -247 -222 -38 -54 -103 -130 -144 -168
l-74 -69 1538 2 c1539 3 1539 3 1579 24 116 63 225 256 225 399 0 41 0 41
-1417 42 -780 0 -1437 -3 -1460 -8z"
                                >
                                </path>
                            </g>
                        </svg>
                        <svg class="flow-svg" id="flowSvg" viewBox="0 0 556 392" preserveAspectRatio="xMidYMid meet" xmlns="http://www.w3.org/2000/svg" aria-hidden="true">
                            <defs>
                                <linearGradient id="flowGrad" x1="0" y1="0" x2="1" y2="1">
                                    <stop offset="0%" stop-color="#22289a" stop-opacity="0">
                                    </stop>
                                    <stop offset="7%" stop-color="#282f9e" stop-opacity=".45">
                                    </stop>
                                    <stop offset="15%" stop-color="#3037a4" stop-opacity=".9">
                                    </stop>
                                    <stop offset="24%" stop-color="#2b32a0" stop-opacity=".7">
                                    </stop>
                                    <stop offset="33%" stop-color="#353ca7" stop-opacity="1">
                                    </stop>
                                    <stop offset="42%" stop-color="#2d34a2" stop-opacity=".75">
                                    </stop>
                                    <stop offset="50%" stop-color="#363da9" stop-opacity=".95">
                                    </stop>
                                    <stop offset="58%" stop-color="#2d34a2" stop-opacity=".75">
                                    </stop>
                                    <stop offset="67%" stop-color="#353ca7" stop-opacity="1">
                                    </stop>
                                    <stop offset="76%" stop-color="#2b32a0" stop-opacity=".7">
                                    </stop>
                                    <stop offset="85%" stop-color="#3037a4" stop-opacity=".9">
                                    </stop>
                                    <stop offset="93%" stop-color="#282f9e" stop-opacity=".45">
                                    </stop>
                                    <stop offset="100%" stop-color="#22289a" stop-opacity="0">
                                    </stop>
                                </linearGradient>
                            </defs>
                        </svg>
                    </div>
                </div>
                <div class="brand-title-wrap" id="brandTitleWrap">
                    <div class="brand-title" data-split style="color:transparent"><span v-for="(ch, i) in brandChars" :key="i" class="t-ch" :style="{ transitionDelay: (95 * i) + 'ms', '--gi': String(i) }">{{ ch }}</span></div>
                </div>
            </div>
            <div class="login-card-wrap" id="loginCardWrap">
                <div class="login-card" id="loginCard">
                    <div class="login-brand">
                        <div class="login-logo-slot" id="loginLogoSlot">
                            <svg class="logo-svg" aria-hidden="true" viewBox="0 0 556 392" preserveAspectRatio="xMidYMid meet" xmlns="http://www.w3.org/2000/svg">
                                <g transform="translate(0.000000,392.000000) scale(0.100000,-0.100000)" fill="#22289a" stroke="#6366f1" stroke-width="110" stroke-linejoin="round" stroke-linecap="round">
                                    <path
                                        class="stroke-path" data-i="0" pathLength="1" d="M600 3781 c-19 -10 -47 -36 -63 -57 -26 -37 -113 -312 -328 -1029
-33 -110 -67 -218 -75 -240 -28 -79 -37 -75 176 -75 206 0 228 4 288 55 47 39
58 66 128 303 35 117 73 231 86 254 13 23 43 56 66 73 44 30 44 30 365 33 379
4 404 1 475 -64 56 -50 88 -109 98 -181 6 -50 6 -50 53 -32 71 26 202 49 328
56 111 6 111 6 106 42 -12 89 -37 164 -85 261 -44 88 -66 118 -143 196 -78 79
-103 98 -186 138 -147 71 -181 76 -577 76 -343 0 -343 0 -337 23 4 12 14 45
22 72 8 28 19 60 24 73 5 13 9 27 9 32 0 6 -79 10 -198 10 -173 0 -202 -2
-232 -19z"
                                    >
                                    </path>
                                    <path
                                        class="stroke-path" data-i="1" pathLength="1" d="M3445 3687 l-60 -112 -517 -3 c-517 -2 -517 -2 -512 -35 31 -188 132
-359 244 -411 42 -20 60 -21 272 -19 228 3 228 3 200 -35 -71 -98 -156 -204
-220 -277 -71 -80 -71 -80 -24 -109 165 -103 325 -141 410 -97 69 36 226 218
363 423 l59 87 747 3 c748 3 748 3 805 31 70 34 118 89 162 182 35 73 66 182
66 228 0 27 0 27 -755 27 l-755 0 55 110 c30 60 55 112 55 115 0 3 -120 5
-267 5 l-268 0 -60 -113z"
                                    >
                                    </path>
                                    <path
                                        class="stroke-path" data-i="2" pathLength="1" d="M3830 2685 l0 -225 -68 0 c-38 0 -135 -14 -218 -31 -133 -28 -162
-31 -264 -26 -63 3 -144 13 -180 23 -70 18 -230 81 -350 137 -474 220 -942
151 -1293 -192 -195 -190 -297 -407 -297 -632 0 -158 41 -260 144 -357 134
-127 317 -153 461 -66 l56 33 -3 -262 c-3 -298 -8 -317 -88 -397 -82 -82 -96
-85 -415 -85 -280 0 -280 0 -330 27 -64 34 -110 79 -143 143 -27 50 -27 50
-27 360 0 303 1 311 23 352 32 61 75 107 119 127 38 17 38 17 35 131 -4 136
17 237 75 355 21 41 39 79 41 83 6 13 -114 -2 -197 -24 -84 -22 -194 -75 -262
-125 -68 -50 -182 -174 -221 -241 -45 -76 -83 -172 -98 -248 -8 -40 -13 -174
-13 -405 0 -321 2 -351 21 -425 76 -284 305 -515 580 -586 66 -17 111 -19 386
-19 327 0 381 6 497 49 174 66 348 236 434 425 67 147 68 153 72 663 5 514 1
563 -49 663 -45 88 -97 125 -178 125 -82 0 -104 -19 -166 -144 -91 -184 -153
-250 -242 -259 -44 -4 -51 -1 -85 31 -65 61 -51 169 43 309 84 129 202 224
340 277 209 80 386 64 668 -60 241 -106 349 -149 419 -165 54 -13 143 -17 421
-21 l352 -5 0 -184 0 -184 -555 0 -555 0 0 -230 0 -230 555 0 555 0 2 -217 c3
-218 3 -218 38 -217 19 1 135 2 258 3 l222 1 0 215 0 215 398 0 c396 0 397 0
447 24 125 59 195 186 195 359 l0 77 -520 0 -520 0 0 185 0 185 268 0 c269 0
269 0 330 30 33 17 77 49 97 72 64 70 105 192 105 310 0 48 0 48 -400 48
l-400 0 0 225 0 225 -260 0 -260 0 0 -225z"
                                    >
                                    </path>
                                    <path
                                        class="stroke-path" data-i="3" pathLength="1" d="M2573 569 c-87 -17 -129 -55 -247 -222 -38 -54 -103 -130 -144 -168
l-74 -69 1538 2 c1539 3 1539 3 1579 24 116 63 225 256 225 399 0 41 0 41
-1417 42 -780 0 -1437 -3 -1460 -8z"
                                    >
                                    </path>
                                </g>
                            </svg>
                        </div>
                        <div class="login-brand-name" data-split style="color:transparent"><span v-for="(ch, i) in brandChars" :key="'b' + i" class="t-lch" :style="{ transitionDelay: (95 * i) + 'ms', '--gi': String(i) }">{{ ch }}</span></div>
                        <div class="login-brand-line">
                        </div>
                    </div>
                    <div class="auth-view active-view" id="loginView">
                        <h1 class="login-title">欢迎回来</h1>
                        <div class="login-form">
                            <div class="input-group">
                                <div class="input-shell">
                                    <svg class="input-icon" viewBox="0 0 24 24" aria-hidden="true">
                                        <path d="M20 21v-2a4 4 0 0 0-4-4H8a4 4 0 0 0-4 4v2">
                                        </path>
                                        <circle cx="12" cy="7" r="4">
                                        </circle>
                                    </svg>
                                    <input class="input-field has-icon" id="accountInput" type="text" placeholder="请输入账号" autocomplete="username" spellcheck="false" autocapitalize="off" autocorrect="off" enterkeyhint="next">
                                </div>
                                <div class="input-error" id="accountError">请输入账号</div>
                            </div>
                            <div class="input-group">
                                <div class="input-shell">
                                    <svg class="input-icon" viewBox="0 0 24 24" aria-hidden="true">
                                        <rect x="4" y="10" width="16" height="11" rx="2">
                                        </rect>
                                        <path d="M8 10V7a4 4 0 0 1 8 0v3">
                                        </path>
                                    </svg>
                                    <input class="input-field has-icon has-eye" id="passwordInput" type="password" placeholder="请输入密码" autocomplete="current-password" enterkeyhint="go">
                                    <button class="eye-toggle" id="eyeToggle" type="button" aria-label="显示密码" aria-pressed="false">
                                        <svg class="eye-icon eye-open" viewBox="0 0 24 24" aria-hidden="true">
                                            <path d="M2 12s3.6-7 10-7 10 7 10 7-3.6 7-10 7-10-7-10-7z">
                                            </path>
                                            <circle cx="12" cy="12" r="3">
                                            </circle>
                                        </svg>
                                        <svg class="eye-icon eye-shut" viewBox="0 0 24 24" aria-hidden="true">
                                            <path d="M9.9 5.2A10.6 10.6 0 0 1 12 5c6.4 0 10 7 10 7a18.4 18.4 0 0 1-2.7 3.6M6.3 6.7A18.5 18.5 0 0 0 2 12s3.6 7 10 7a10.4 10.4 0 0 0 4.1-.8">
                                            </path>
                                            <path d="M10.1 10.1a3 3 0 0 0 4.2 4.2">
                                            </path>
                                            <line x1="3" y1="3" x2="21" y2="21">
                                            </line>
                                        </svg>
                                    </button>
                                </div>
                                <div class="input-meta">
                                    <div class="input-error" id="passwordError">请输入密码</div>
                                    <button class="forgot-link" id="forgotBtn" type="button">忘记密码？</button>
                                </div>
                            </div>
                            <div class="login-btn-wrap">
                                <button class="login-btn" id="loginBtn" type="button">
                                    <span class="login-btn-text" id="btnText">进入工作台<span class="btn-arrow">
                                    </span>
                                    </span>
                                    <span class="btn-spinner">
                                    </span>
                                    <span class="btn-check">
                                    </span>
                                </button>
                            </div>
                        </div>
                        <div class="login-footer">
                            <div class="login-switch-wrap">
                                <span>还没有账号？</span>
                                <button class="login-switch-link" id="toRegisterBtn" type="button">立即注册</button>
                            </div>
                        </div>
                    </div>
                    <div class="auth-view hidden-view" id="registerView">
                        <h1 class="register-title">创建账号</h1>
                        <p class="register-subtitle">开通你的智享全链工作台</p>
                        <div class="login-form">
                            <div class="input-group">
                                <div class="input-shell">
                                    <svg class="input-icon" viewBox="0 0 24 24" aria-hidden="true">
                                        <path d="M20 21v-2a4 4 0 0 0-4-4H8a4 4 0 0 0-4 4v2">
                                        </path>
                                        <circle cx="12" cy="7" r="4">
                                        </circle>
                                    </svg>
                                    <input class="input-field has-icon" id="regAccountInput" type="text" placeholder="商户名 / 手机号" autocomplete="username" spellcheck="false" autocapitalize="off" autocorrect="off" enterkeyhint="next">
                                </div>
                                <div class="input-error" id="regAccountError">请输入账号</div>
                            </div>
                            <div class="input-group">
                                <div class="input-shell">
                                    <svg class="input-icon" viewBox="0 0 24 24" aria-hidden="true">
                                        <rect x="4" y="10" width="16" height="11" rx="2">
                                        </rect>
                                        <path d="M8 10V7a4 4 0 0 1 8 0v3">
                                        </path>
                                    </svg>
                                    <input class="input-field has-icon has-eye" id="regPasswordInput" type="password" placeholder="请输入密码" autocomplete="new-password" enterkeyhint="next">
                                    <button class="eye-toggle" id="regEye1" type="button" aria-label="显示密码" aria-pressed="false">
                                        <svg class="eye-icon eye-open" viewBox="0 0 24 24" aria-hidden="true">
                                            <path d="M2 12s3.6-7 10-7 10 7 10 7-3.6 7-10 7-10-7-10-7z">
                                            </path>
                                            <circle cx="12" cy="12" r="3">
                                            </circle>
                                        </svg>
                                        <svg class="eye-icon eye-shut" viewBox="0 0 24 24" aria-hidden="true">
                                            <path d="M9.9 5.2A10.6 10.6 0 0 1 12 5c6.4 0 10 7 10 7a18.4 18.4 0 0 1-2.7 3.6M6.3 6.7A18.5 18.5 0 0 0 2 12s3.6 7 10 7a10.4 10.4 0 0 0 4.1-.8">
                                            </path>
                                            <path d="M10.1 10.1a3 3 0 0 0 4.2 4.2">
                                            </path>
                                            <line x1="3" y1="3" x2="21" y2="21">
                                            </line>
                                        </svg>
                                    </button>
                                </div>
                                <div class="pwd-meter" id="pwdMeter">
                                    <div class="pwd-bars">
                                        <i>
                                        </i>
                                        <i>
                                        </i>
                                        <i>
                                        </i>
                                    </div>
                                    <span class="pwd-label" id="pwdLabel">
                                    </span>
                                </div>
                                <div class="input-error" id="regPasswordError">请输入密码</div>
                            </div>
                            <div class="input-group">
                                <div class="input-shell">
                                    <svg class="input-icon" viewBox="0 0 24 24" aria-hidden="true">
                                        <rect x="4" y="10" width="16" height="11" rx="2">
                                        </rect>
                                        <path d="M8 10V7a4 4 0 0 1 8 0v3">
                                        </path>
                                    </svg>
                                    <input class="input-field has-icon has-eye" id="regConfirmInput" type="password" placeholder="请再次输入密码" autocomplete="new-password" enterkeyhint="go">
                                    <button class="eye-toggle" id="regEye2" type="button" aria-label="显示密码" aria-pressed="false">
                                        <svg class="eye-icon eye-open" viewBox="0 0 24 24" aria-hidden="true">
                                            <path d="M2 12s3.6-7 10-7 10 7 10 7-3.6 7-10 7-10-7-10-7z">
                                            </path>
                                            <circle cx="12" cy="12" r="3">
                                            </circle>
                                        </svg>
                                        <svg class="eye-icon eye-shut" viewBox="0 0 24 24" aria-hidden="true">
                                            <path d="M9.9 5.2A10.6 10.6 0 0 1 12 5c6.4 0 10 7 10 7a18.4 18.4 0 0 1-2.7 3.6M6.3 6.7A18.5 18.5 0 0 0 2 12s3.6 7 10 7a10.4 10.4 0 0 0 4.1-.8">
                                            </path>
                                            <path d="M10.1 10.1a3 3 0 0 0 4.2 4.2">
                                            </path>
                                            <line x1="3" y1="3" x2="21" y2="21">
                                            </line>
                                        </svg>
                                    </button>
                                </div>
                                <div class="input-error" id="regConfirmError">两次密码不一致</div>
                            </div>
                            <div class="login-btn-wrap">
                                <button class="login-btn" id="registerBtn" type="button">
                                    <span class="login-btn-text" id="regBtnText">注册并进入<span class="btn-arrow">
                                    </span>
                                    </span>
                                    <span class="btn-spinner">
                                    </span>
                                    <span class="btn-check">
                                    </span>
                                </button>
                            </div>
                        </div>
                        <div class="register-footer">
                            <button class="login-switch-link" id="toLoginBtn" type="button">返回登录</button>
                        </div>
                    </div>
                    <div class="auth-view hidden-view" id="mfaView">
                        <h1 class="login-title">安全验证</h1>
                        <p class="register-subtitle">请输入 6 位动态验证码</p>
                        <div class="login-form">
                            <div class="input-group">
                                <div class="input-shell">
                                    <input class="input-field has-icon" id="mfaCodeInput" type="tel" inputmode="numeric" maxlength="6" placeholder="6 位动态验证码" autocomplete="one-time-code">
                                </div>
                                <div class="input-error" id="mfaError">请输入 6 位动态验证码</div>
                            </div>
                            <div class="login-btn-wrap">
                                <button class="login-btn" id="mfaBtn" type="button">
                                    <span class="login-btn-text" id="mfaBtnText">验证并进入<span class="btn-arrow">→</span></span>
                                    <span class="btn-spinner">
                                    </span>
                                    <span class="btn-check">
                                    </span>
                                </button>
                            </div>
                        </div>
                        <div class="register-footer">
                            <button class="login-switch-link" id="mfaBackBtn" type="button">返回登录</button>
                        </div>
                    </div>
                </div>
            </div>
        </div>
        <div class="toast" id="toast">
            <span class="toast-icon" id="toastIcon">
            </span>
            <span id="toastText">
            </span>
        </div>
        <div id="zxqlFooterCanvas" style="position:fixed;left:0;top:0;width:100%;height:var(--canvas-h,100vh);z-index:15;pointer-events:none">
            <div id="zxqlFooter" style="position:absolute;left:0;right:0;bottom:calc(12px + env(safe-area-inset-bottom,0px));text-align:center;font-size:11px;font-weight:400;color:#d4d4d4;letter-spacing:.04em;line-height:1.4;user-select:none;-webkit-user-select:none;pointer-events:none;opacity:1">智享全链 · AI 数字员工平台</div>
        </div>
    </div>
</template>

<script setup lang="ts">
import { onBeforeUnmount, onMounted, ref } from 'vue'
import { onLoad, onReady } from '@dcloudio/uni-app'
import { useUserStore } from '@/stores/user'
import { authApi, DEMO_ACCOUNT, DEMO_PASSWORD, registerAndAutoLogin } from '@/api/modules/auth'
import { get } from '@/api/request'
import { clearSavedCredentials, getSavedAccount, getSavedPassword, syncSavedCredentials } from '@/api/storage'

/**
 * 原生启动登录壳层（MS-MOB-NATIVE-STARTUP-LOGIN-01）
 * 视觉/动画由已冻结原型平移为 uni-app Vue 页面（非 iframe/web-view/静态重定向）；
 * 认证链路走真实 authApi.login / loginSilent / verifyMfa / /tenant/register。
 * 启动加载严格 3800ms；logout=1 跳过启动直接显示登录表单；密码为空隐藏眼睛。
 */
const SPLASH_MS = 3800
const userStore = useUserStore()
const shellRef = ref<HTMLElement | null>(null)

/** 品牌标题逐字（t-ch / t-lch 动画依赖 span 节点） */
const brandChars = ['智', '享', '全', '链']
/** 点阵粒子（原型 14 点阵/粒子层：确定性参数，不引入随机导致证据抖动） */
const particles = Array.from({ length: 24 }, (_, i) => {
  const left = [8, 16, 26, 39, 52, 63, 74, 86, 94, 12, 22, 33, 46, 58, 69, 80, 90, 18, 30, 44, 61, 72, 84, 96][i]
  const top = [22, 64, 38, 72, 18, 56, 30, 68, 44, 86, 12, 50, 80, 26, 62, 40, 74, 58, 88, 34, 20, 48, 82, 54][i]
  const size = [3, 4, 2, 5, 3, 4, 2, 3, 4, 2, 5, 3][i % 12]
  const color = i % 3 === 0 ? 'rgba(99,102,241,.58)' : i % 3 === 1 ? 'rgba(167,139,250,.55)' : 'rgba(129,140,248,.52)'
  return {
    id: i,
    style: {
      left: left + '%',
      top: top + '%',
      width: size + 'px',
      height: size + 'px',
      background: color,
      boxShadow: '0 0 ' + (size * 2) + 'px ' + color,
      '--pd': (6.5 + (i % 5) * 0.7) + 's',
      '--pb': (2.4 + (i % 4) * 0.5) + 's',
      animationDelay: (i * 0.18) + 's',
    } as Record<string, string>,
  }
})

let logoutMode = false
let demoMode = false
let initialView: 'login' | 'register' = 'login'
let submitting = false
let redirected = false
let mfaToken = ''
let toastTimer: ReturnType<typeof setTimeout> | null = null
let splashTimer: ReturnType<typeof setTimeout> | null = null
let cardCleanTimer: ReturnType<typeof setTimeout> | null = null
const timers: Array<ReturnType<typeof setTimeout>> = []
const cleanups: Array<() => void> = []

function root(): HTMLElement | null {
  const raw = shellRef.value as any
  if (raw && typeof raw.querySelector === 'function') return raw as HTMLElement
  // uni-app App 端模板 ref 可能是组件/包装实例，真实 DOM 在 $el 上
  if (raw?.$el && typeof raw.$el.querySelector === 'function') return raw.$el as HTMLElement
  // App WebView 兜底：避免 ref 形态差异阻断启动计时器
  if (typeof document !== 'undefined') {
    return document.querySelector('.zx-startup-shell') as HTMLElement | null
  }
  return null
}
function $id<T = any>(id: string): T | null {
  const r = root()
  if (!r || typeof r.querySelector !== 'function') return null
  return (r.querySelector('#' + id) as T | null) ?? null
}
function $sel<T = any>(sel: string): T | null {
  const r = root()
  if (!r || typeof r.querySelector !== 'function') return null
  return (r.querySelector(sel) as T | null) ?? null
}
/** uni-app H5 把 <input> 编译成 <uni-input> 包装层，真实可输入元素在其内部 */
function inputOf(id: string): HTMLInputElement | null {
  const el = $id(id) as any
  if (!el) return null
  const inner = el.querySelector ? el.querySelector('input,textarea') : null
  return (inner || el) as HTMLInputElement
}
function later(fn: () => void, ms: number): ReturnType<typeof setTimeout> {
  const t = setTimeout(() => {
    const i = timers.indexOf(t)
    if (i >= 0) timers.splice(i, 1)
    if (!redirected) fn()
  }, ms)
  timers.push(t)
  return t
}
function clearTimers(): void {
  for (const t of timers) clearTimeout(t)
  timers.length = 0
  if (splashTimer) { clearTimeout(splashTimer); splashTimer = null }
  if (toastTimer) { clearTimeout(toastTimer); toastTimer = null }
  if (cardCleanTimer) { clearTimeout(cardCleanTimer); cardCleanTimer = null }
}
function on(el: any, type: string, handler: (e: any) => void, opts?: any): void {
  if (!el) return
  el.addEventListener(type, handler, opts)
  cleanups.push(() => { try { el.removeEventListener(type, handler, opts) } catch { /* 忽略 */ } })
}
function toast(text: string, icon = '✓'): void {
  const box = $id('toast')
  const t = $id('toastText')
  const ic = $id('toastIcon')
  if (t) t.textContent = text
  if (ic) ic.textContent = icon
  if (box) box.classList.add('visible')
  if (toastTimer) clearTimeout(toastTimer)
  toastTimer = setTimeout(() => { box?.classList.remove('visible'); toastTimer = null }, 2200)
}
function setError(input: any, errEl: any, message: string): void {
  if (input) { input.classList.remove('shake'); input.classList.add('has-error'); void input.offsetWidth; input.classList.add('shake') }
  if (errEl) { errEl.textContent = message; errEl.classList.add('visible') }
}
function clearError(input: any, errEl: any): void {
  if (input) input.classList.remove('has-error', 'shake')
  if (errEl) errEl.classList.remove('visible')
}
function syncCardHeight(): void {
  const card = $id('loginCard')
  if (!card) return
  const h = ($sel('.auth-view.active-view') as HTMLElement | null)?.offsetHeight || 0
  if (h > 0) {
    card.style.height = h + 'px'
    if (cardCleanTimer) clearTimeout(cardCleanTimer)
    cardCleanTimer = setTimeout(() => { card.style.height = ''; cardCleanTimer = null }, 480)
  }
}
function switchView(view: 'login' | 'register' | 'mfa'): void {
  const map: Record<string, string> = { login: 'loginView', register: 'registerView', mfa: 'mfaView' }
  for (const id of ['loginView', 'registerView', 'mfaView']) {
    const el = $id(id)
    if (!el) continue
    if (id === map[view]) { el.classList.add('active-view'); el.classList.remove('hidden-view') }
    else { el.classList.add('hidden-view'); el.classList.remove('active-view') }
  }
  syncCardHeight()
  if (view === 'login') { try { inputOf('accountInput')?.focus() } catch { /* 忽略 */ } }
  if (view === 'register') { try { inputOf('regAccountInput')?.focus() } catch { /* 忽略 */ } }
  if (view === 'mfa') { try { inputOf('mfaCodeInput')?.focus() } catch { /* 忽略 */ } }
}
function goHome(): void {
  if (redirected) return
  redirected = true
  clearTimers()
  uni.reLaunch({
    url: '/pages/home/home',
    fail: () => { redirected = false; toast('跳转失败，请手动进入首页', 'ℹ') },
  })
}
function showLoginCard(): void {
  $id('splashBg')?.classList.add('visible')
  $id('splashNoise')?.classList.add('visible')
  $id('logoStage')?.querySelector('.logo-svg')?.classList.add('done')
  $id('brandTitleWrap')?.classList.add('visible')
  $id('animPhase')?.classList.add('hidden')
  const wrap = $id('loginCardWrap')
  if (wrap) { wrap.classList.add('kb-smooth'); wrap.classList.add('visible') }
  $id('loginLogoSlot')?.classList.add('login-logo-breath-active')
  const slotPaths = root()?.querySelectorAll('#loginLogoSlot .stroke-path') || []
  slotPaths.forEach((sp: any) => {
    try { sp.style.strokeDashoffset = '0'; sp.style.strokeOpacity = '0'; sp.style.fillOpacity = '1' } catch { /* 忽略 */ }
  })
}
function bindEye(inputId: string, btnId: string, errId: string): void {
  const input = inputOf(inputId)
  const wrapper = $id(inputId)
  const btn = $id(btnId)
  const err = $id(errId)
  if (!input || !btn) return
  const shell = input.closest('.input-shell')
  const sync = (): void => {
    const has = !!input.value
    shell?.classList.toggle('has-value', has)
    if (!has) {
      btn.classList.remove('show')
      input.type = 'password'
      btn.setAttribute('aria-pressed', 'false')
      btn.setAttribute('aria-label', '显示密码')
    }
  }
  on(btn, 'click', (e: Event) => {
    e.preventDefault()
    const show = input.type === 'password'
    input.type = show ? 'text' : 'password'
    btn.classList.toggle('show', show)
    btn.setAttribute('aria-pressed', show ? 'true' : 'false')
    btn.setAttribute('aria-label', show ? '隐藏密码' : '显示密码')
    try { const n = input.value.length; input.setSelectionRange(n, n) } catch { /* 忽略 */ }
  })
  on(input, 'input', () => { clearError(wrapper, err); sync() })
  sync()
}
function updateRegisterMeter(): void {
  const pwd = inputOf('regPasswordInput')?.value || ''
  const meter = $id('pwdMeter')
  const label = $id('pwdLabel')
  if (!meter) return
  if (!pwd) { meter.classList.remove('visible', 'lv1', 'lv2', 'lv3'); if (label) label.textContent = ''; return }
  let score = 0
  if (pwd.length >= 8) score++
  if (/[a-zA-Z]/.test(pwd) && /\d/.test(pwd)) score++
  if (/[^a-zA-Z0-9]/.test(pwd)) score++
  meter.classList.add('visible')
  meter.classList.toggle('lv1', score <= 1)
  meter.classList.toggle('lv2', score === 2)
  meter.classList.toggle('lv3', score >= 3)
  if (label) label.textContent = score <= 1 ? '弱' : score === 2 ? '中' : '强'
}
function syncConfirm(): void {
  const pwdInput = inputOf('regPasswordInput')
  const confirm = inputOf('regConfirmInput')
  const confirmWrap = $id('regConfirmInput')
  const err = $id('regConfirmError')
  if (!pwdInput || !confirm) return
  if (confirm.value && pwdInput.value !== confirm.value) {
    confirmWrap?.classList.add('has-error'); err?.classList.add('visible')
    if (err) err.textContent = '两次密码不一致'
  } else { confirmWrap?.classList.remove('has-error'); err?.classList.remove('visible') }
}
function startSplash(): void {
  $id('splashBg')?.classList.add('visible')
  $id('splashNoise')?.classList.add('visible')
  later(() => { $id('splashParticles')?.classList.add('active') }, 200)
  // logo 描边绘制（真实 DOM/Web Animations，H5）；不支持时直接显示描边结果
  const paths = root()?.querySelectorAll('#logoStage .stroke-path') || []
  paths.forEach((p: any, i: number) => {
    try {
      p.style.strokeDasharray = '.52 .48'
      p.style.strokeDashoffset = '1'
      if (typeof p.animate === 'function') {
        p.animate([{ strokeDashoffset: 1 }, { strokeDashoffset: 0, fillOpacity: 1 }], {
          duration: 720, delay: 240 + i * 110, easing: 'cubic-bezier(.45,.05,.55,.95)', fill: 'forwards',
        })
      } else { p.style.strokeDashoffset = '0'; p.style.fillOpacity = '1' }
    } catch { /* 忽略 */ }
  })
  later(() => { $id('brandTitleWrap')?.classList.add('visible') }, 1500)
  later(() => {
    $id('logoStage')?.querySelector('.logo-svg')?.classList.add('done')
    $id('brandLogoWrap')?.classList.add('logo-breath-active')
  }, 2200)
  splashTimer = later(() => { splashTimer = null; finishSplash() }, SPLASH_MS)
}
function finishSplash(): void {
  if (redirected) return
  showLoginCard()
  gate()
}
async function autoLogin(cred: { u: string; p: string }): Promise<void> {
  try {
    const result = await authApi.loginSilent({ username: cred.u, password: cred.p, rememberMe: true })
    if (result.mfaRequired) { mfaToken = result.mfaToken || ''; switchView('mfa'); return }
    userStore.applyLoginResult(result)
    syncSavedCredentials(true, cred.u, cred.p)
    goHome()
  } catch {
    clearSavedCredentials()
    showLoginCard()
    switchView('login')
    toast('自动登录失败，请重新登录', 'ℹ')
  }
}
async function runDemoLogin(): Promise<void> {
  if (submitting) return
  submitting = true
  const acc = inputOf('accountInput')
  const pwd = inputOf('passwordInput')
  if (acc) acc.value = DEMO_ACCOUNT
  if (pwd) pwd.value = DEMO_PASSWORD
  acc?.closest('.input-shell')?.classList.toggle('has-value', !!acc?.value)
  pwd?.closest('.input-shell')?.classList.toggle('has-value', !!pwd?.value)
  // 仅打印长度，绝不打印明文口令
  console.log('[login] demo accountLen=%d passwordLen=%d', DEMO_ACCOUNT.length, DEMO_PASSWORD.length)
  try {
    const result = await authApi.loginSilent({ username: DEMO_ACCOUNT, password: DEMO_PASSWORD, rememberMe: true })
    if (result.mfaRequired) { mfaToken = result.mfaToken || ''; switchView('mfa'); return }
    userStore.applyLoginResult(result)
    goHome()
  } catch (err: any) {
    toast(err?.message || '演示登录失败', '✕')
  } finally { submitting = false }
}
function gate(): void {
  showLoginCard()
  if (logoutMode) { switchView('login'); return }
  if (demoMode) { void runDemoLogin(); return }
  // 显式注册入口（/pages/register/register → login?view=register）必须展示当前原生注册视图，
  // 即使本机存有旧账号凭据也不绕过注册入口；普通登录入口仍保持记住账号自动登录。
  if (initialView === 'register') { switchView('register'); return }
  const u = getSavedAccount()
  const p = getSavedPassword()
  if (u && p) { void autoLogin({ u, p }); return }
  if (userStore.isLoggedIn) { goHome(); return }
  switchView(initialView)
}
async function handleLogin(): Promise<void> {
  if (submitting || redirected) return
  const accWrap = $id('accountInput')
  const pwdWrap = $id('passwordInput')
  const accEl = inputOf('accountInput')
  const pwdEl = inputOf('passwordInput')
  const acc = (accEl?.value || '').trim()
  const pwd = pwdEl?.value || ''
  clearError(accWrap, $id('accountError'))
  clearError(pwdWrap, $id('passwordError'))
  let bad = false
  if (!acc) { setError(accWrap, $id('accountError'), '请输入账号'); bad = true }
  if (!pwd) { setError(pwdWrap, $id('passwordError'), '请输入密码'); bad = true }
  if (bad) return
  submitting = true
  const btn = $id('loginBtn')
  btn?.classList.add('loading')
  try {
    const result = await authApi.login({ username: acc, password: pwd, rememberMe: true })
    if (result.mfaRequired) {
      mfaToken = result.mfaToken || ''
      btn?.classList.remove('loading')
      switchView('mfa')
      return
    }
    userStore.applyLoginResult(result)
    syncSavedCredentials(true, acc, pwd)
    btn?.classList.remove('loading')
    btn?.classList.add('success')
    setTimeout(() => { $id('loginCard')?.classList.add('success-transition') }, 120)
    later(() => goHome(), 1200)
  } catch (err: any) {
    btn?.classList.remove('loading')
    toast(err?.message || '登录失败，请重试', '✕')
  } finally { submitting = false }
}
async function handleMfaVerify(): Promise<void> {
  if (submitting) return
  const codeWrap = $id('mfaCodeInput')
  const codeEl = inputOf('mfaCodeInput')
  const errEl = $id('mfaError')
  const code = (codeEl?.value || '').trim()
  clearError(codeWrap, errEl)
  if (!/^\d{6}$/.test(code)) { setError(codeWrap, errEl, '请输入 6 位动态验证码'); return }
  submitting = true
  const btn = $id('mfaBtn')
  btn?.classList.add('loading')
  try {
    const result = await authApi.verifyMfa(mfaToken, code)
    userStore.applyLoginResult(result)
    const acc = inputOf('accountInput')?.value.trim() || ''
    const pwd = inputOf('passwordInput')?.value || ''
    if (acc && pwd) syncSavedCredentials(true, acc, pwd)
    btn?.classList.remove('loading')
    btn?.classList.add('success')
    later(() => goHome(), 600)
  } catch (err: any) {
    btn?.classList.remove('loading')
    toast(err?.message || '验证码错误，请重试', '✕')
  } finally { submitting = false }
}
async function handleRegister(): Promise<void> {
  if (submitting || redirected) return
  const accWrap = $id('regAccountInput')
  const pwdWrap = $id('regPasswordInput')
  const confirmWrap = $id('regConfirmInput')
  const accEl = inputOf('regAccountInput')
  const pwdEl = inputOf('regPasswordInput')
  const confirmEl = inputOf('regConfirmInput')
  const acc = (accEl?.value || '').trim()
  const pwd = pwdEl?.value || ''
  const confirm = confirmEl?.value || ''
  clearError(accWrap, $id('regAccountError'))
  clearError(pwdWrap, $id('regPasswordError'))
  clearError(confirmWrap, $id('regConfirmError'))
  let bad = false
  if (!acc) { setError(accWrap, $id('regAccountError'), '请输入账号'); bad = true }
  else if (/^\d+$/.test(acc) && !/^1\d{10}$/.test(acc)) { setError(accWrap, $id('regAccountError'), '手机号需 11 位、1 开头，或直接输入商户名'); bad = true }
  if (!pwd) { setError(pwdWrap, $id('regPasswordError'), '请输入密码'); bad = true }
  else if (pwd.length < 6) { setError(pwdWrap, $id('regPasswordError'), '密码至少 6 位'); bad = true }
  if (!confirm) { setError(confirmWrap, $id('regConfirmError'), '请确认密码'); bad = true }
  else if (pwd && confirm !== pwd) { setError(confirmWrap, $id('regConfirmError'), '两次密码不一致'); bad = true }
  if (bad) return
  submitting = true
  const btn = $id('registerBtn')
  btn?.classList.add('loading')
  try {
    // 真实注册配置检查（短信验证开关）；注册走真实 /tenant/register
    let smsOn = false
    try {
      const cfg: any = await get('/tenant/register/config')
      smsOn = !!(cfg?.smsVerifyEnabled ?? cfg?.data?.smsVerifyEnabled ?? cfg?.data?.config?.smsVerifyEnabled)
    } catch { /* 配置读取失败不阻断真实注册，由后端返回最终结果 */ }
    if (smsOn) { btn?.classList.remove('loading'); toast('当前开启短信验证，请稍后重试', 'ℹ'); return }
    // 注册即开通 → 保存账号密码与「记住我」→ 立即真实登录；MFA 进 MFA 视图，失败不写登录态/不进首页
    const outcome = await registerAndAutoLogin({
      companyName: acc + '商户',
      contactMobile: acc,
      adminUsername: acc,
      adminPassword: pwd,
      adminRealName: acc,
      contactPerson: acc,
    }, {
      register: (p) => authApi.register(p),
      login: (p) => authApi.login(p),
      saveCredentials: (remember, username, credential) => syncSavedCredentials(remember, username, credential),
      applyLoginResult: (r) => userStore.applyLoginResult(r),
    })
    btn?.classList.remove('loading')
    if (outcome.status === 'mfa') {
      mfaToken = outcome.mfaToken
      switchView('mfa')
      toast('注册成功，请完成动态验证码验证', 'ℹ')
      return
    }
    if (outcome.status === 'retry') {
      toast(outcome.message || '注册失败，请稍后重试', '✕')
      return
    }
    btn?.classList.add('success')
    toast('注册成功，已自动登录', '✓')
    later(() => goHome(), 600)
  } catch (err: any) {
    btn?.classList.remove('loading')
    toast(err?.message || '注册失败，请稍后重试', '✕')
  } finally {
    btn?.classList.remove('loading')
    submitting = false
  }
}

onLoad((options: any) => {
  const search = typeof window !== 'undefined' ? window.location.search || '' : ''
  const hashQuery = typeof window !== 'undefined' ? (window.location.hash.split('?')[1] || '') : ''
  const hasParam = (key: string) => String(options?.[key] ?? '') === '1' || new RegExp('[?&]' + key + '=1(?:&|$)').test(search) || new RegExp('(?:^|[?&])' + key + '=1(?:&|$)').test(hashQuery)
  logoutMode = hasParam('logout')
  demoMode = hasParam('demo')
  if (String(options?.view ?? '') === 'register' || /[?&]view=register(?:&|$)/.test(search) || /(?:^|[?&])view=register(?:&|$)/.test(hashQuery)) {
    initialView = 'register'
  }
  if (logoutMode) { try { clearSavedCredentials() } catch { /* 忽略 */ } }
})

onMounted(() => {
  const r = root()
  if (r) {
    try {
      r.style.setProperty('--wrap-h', window.innerHeight + 'px')
      r.style.setProperty('--card-top', Math.max(24, Math.round((window.innerHeight - 544) / 2)) + 'px')
      r.style.setProperty('--canvas-h', window.innerHeight + 'px')
    } catch { /* 忽略 */ }
  }
  // 眼标：密码为空隐藏（.has-value 由输入同步），单一眼标按钮；登录/注册两个密码框各一
  bindEye('passwordInput', 'eyeToggle', 'passwordError')
  bindEye('regPasswordInput', 'regEye1', 'regPasswordError')
  bindEye('regConfirmInput', 'regEye2', 'regConfirmError')
  on(inputOf('regPasswordInput'), 'input', () => { clearError($id('regPasswordInput'), $id('regPasswordError')); updateRegisterMeter(); syncConfirm() })
  on(inputOf('regConfirmInput'), 'input', () => { clearError($id('regConfirmInput'), $id('regConfirmError')); syncConfirm() })
  on(inputOf('regAccountInput'), 'input', () => { clearError($id('regAccountInput'), $id('regAccountError')) })
  on(inputOf('accountInput'), 'input', () => { clearError($id('accountInput'), $id('accountError')) })
  on($id('loginBtn'), 'click', (e: Event) => { e.preventDefault(); void handleLogin() })
  on($id('registerBtn'), 'click', (e: Event) => { e.preventDefault(); void handleRegister() })
  on($id('mfaBtn'), 'click', (e: Event) => { e.preventDefault(); void handleMfaVerify() })
  on($id('toRegisterBtn'), 'click', (e: Event) => { e.preventDefault(); switchView('register') })
  on($id('toLoginBtn'), 'click', (e: Event) => { e.preventDefault(); switchView('login') })
  on($id('mfaBackBtn'), 'click', (e: Event) => { e.preventDefault(); switchView('login') })
  on($id('forgotBtn'), 'click', (e: Event) => { e.preventDefault(); toast('忘记密码请联系平台管理员重置', 'ℹ') })
  on($id('mfaCodeInput'), 'input', () => { clearError($id('mfaCodeInput'), $id('mfaError')) })
  on(inputOf('accountInput'), 'keydown', (e: KeyboardEvent) => { if (e.key === 'Enter') { e.preventDefault(); inputOf('passwordInput')?.focus() } })
  on(inputOf('passwordInput'), 'keydown', (e: KeyboardEvent) => { if (e.key === 'Enter') { e.preventDefault(); void handleLogin() } })
  on(inputOf('regAccountInput'), 'keydown', (e: KeyboardEvent) => { if (e.key === 'Enter') { e.preventDefault(); inputOf('regPasswordInput')?.focus() } })
  on(inputOf('regPasswordInput'), 'keydown', (e: KeyboardEvent) => { if (e.key === 'Enter') { e.preventDefault(); inputOf('regConfirmInput')?.focus() } })
  on(inputOf('regConfirmInput'), 'keydown', (e: KeyboardEvent) => { if (e.key === 'Enter') { e.preventDefault(); void handleRegister() } })
  on(inputOf('mfaCodeInput'), 'keydown', (e: KeyboardEvent) => { if (e.key === 'Enter') { e.preventDefault(); void handleMfaVerify() } })

  // 初始同步眼标状态：空密码隐藏
  $id('passwordInput')?.closest('.input-shell')?.classList.remove('has-value')
  $id('regPasswordInput')?.closest('.input-shell')?.classList.remove('has-value')
  $id('regConfirmInput')?.closest('.input-shell')?.classList.remove('has-value')

  if (logoutMode) {
    // logout=1：跳过启动动画，直接展示登录表单，不重复播放 3.8 秒启动
    showLoginCard()
    switchView('login')
  } else if (initialView === 'register' && !demoMode) {
    // 直接进入注册视图（旧 register 路由兼容）：同样走完整启动动画
    startSplash()
  } else {
    startSplash()
  }
})

onReady(() => {
  // #ifdef APP-PLUS
  // 关闭原生启动界面，展示原生启动登录壳层（避免双启动页叠层）
  setTimeout(() => {
    try { plus.navigator.closeSplashscreen() } catch { /* 忽略 */ }
  }, 30)
  // #endif
})

onBeforeUnmount(() => {
  redirected = true
  clearTimers()
  for (const c of cleanups.splice(0)) { try { c() } catch { /* 忽略 */ } }
})


</script>

<style lang="scss" scoped>

/* #ifndef MP-WEIXIN */
*,*::before,*::after{margin:0;padding:0;box-sizing:border-box}
/* #endif */ .zx-startup-shell{--brand-50:#eef2ff;--brand-400:#818cf8;--brand-600:#4f46e5;--brand-700:#4338ca;--gray-200:#e5e5e5;--gray-300:#d4d4d4;--gray-400:#a3a3a3;--gray-700:#404040;--gray-800:#262626;--gray-900:#171717;--red-400:#f87171;--red-500:#ef4444;--green-500:#22c55e;--t-enter:280ms;--t-fade:180ms;--t-switch:280ms;--t-micro:120ms;--t-fast:80ms;--t-slow:450ms;--t-bg:400ms;--t-shake:150ms;--spring:cubic-bezier(.22,1,.36,1);--ease-out:cubic-bezier(.16,1,.3,1);--ease-in-out:cubic-bezier(.65,0,.35,1);--input-sd:175ms;--kb-ease:cubic-bezier(.22,1,.36,1);--bg-glow-a:rgba(255,255,255,.92);--bg-glow-b:rgba(239,236,255,.75);--bg-grad-0:#fbfbfe;--bg-grad-1:#f5f4ff;--bg-grad-2:#f0efff;--bg-grad-3:#f6f4ff;--bg-grad-4:#fcfcfe;} .zx-startup-shell{--bg-base:linear-gradient(168deg,#fbfbfe 0%,#f5f4ff 24%,#f0efff 46%,#f6f4ff 66%,#fcfcfe 100%);width:100%;height:100%;overflow:hidden;font-family:-apple-system,BlinkMacSystemFont,"Segoe UI","PingFang SC","Hiragino Sans GB","Microsoft YaHei",sans-serif;background-color:#f2f1ff;background-image:var(--bg-base);color:var(--gray-900);-webkit-font-smoothing:antialiased;-moz-osx-font-smoothing:grayscale} .zx-startup-shell{position:fixed;top:0;left:0;right:0;bottom:0;z-index:50;overflow:hidden} button,input{font-family:inherit;-webkit-tap-highlight-color:transparent;touch-action:manipulation} .splash-bg{position:fixed;top:0;left:0;right:0;bottom:0;height:var(--wrap-h,100vh);z-index:0;contain:layout style;background-color:#f2f1ff;background:radial-gradient(120% 80% at 58% 8%,var(--bg-glow-a) 0%,rgba(255,255,255,0) 46%),radial-gradient(100% 70% at 42% 100%,var(--bg-glow-b) 0%,rgba(255,255,255,0) 52%),linear-gradient(168deg,var(--bg-grad-0) 0%,var(--bg-grad-1) 24%,var(--bg-grad-2) 46%,var(--bg-grad-3) 66%,var(--bg-grad-4) 100%);opacity:1} .splash-bg .core-glow{position:absolute;top:42%;left:58%;width:760px;height:560px;transform:translate(-50%,-50%);background:radial-gradient(ellipse at center,rgba(129,140,248,.10),rgba(167,139,250,.05) 42%,transparent 72%);filter:blur(6px);opacity:0;animation:coreBreathe 8s var(--ease-in-out) infinite alternate} .splash-bg.visible .core-glow{opacity:1}@keyframes coreBreathe{0%{opacity:.55;transform:translate(-50%,-50%) scale(.94)}100%{opacity:1;transform:translate(-50%,-50%) scale(1.06)}} .splash-bg::before,.splash-bg::after,.bg-glow-3,.bg-glow-4{content:'';position:absolute;border-radius:50%;opacity:0;transition:opacity var(--t-bg) var(--ease-out)} .splash-bg::before{top:15%;left:50%;width:720px;height:720px;transform:translate(-50%,-40%);background:radial-gradient(ellipse at center,rgba(79,70,229,.10),rgba(79,70,229,.05) 30%,rgba(79,70,229,.02) 55%,transparent 75%);animation:bgDrift1 75s ease-in-out infinite} .splash-bg.visible::before{opacity:1} .splash-bg::after{top:30%;left:58%;width:560px;height:560px;transform:translate(-50%,-30%);background:radial-gradient(ellipse at center,rgba(139,92,246,.07),rgba(167,139,250,.04) 35%,rgba(196,181,253,.02) 60%,transparent 75%);transition-delay:80ms;animation:bgDrift2 85s ease-in-out infinite} .splash-bg.visible::after{opacity:1} .bg-glow-3{top:58%;left:38%;width:440px;height:440px;transform:translate(-50%,-50%);background:radial-gradient(ellipse at center,rgba(99,102,241,.06),rgba(79,70,229,.03) 40%,transparent 80%);transition-delay:140ms;animation:bgDrift3 65s ease-in-out infinite} .splash-bg.visible .bg-glow-3{opacity:1} .bg-glow-4{top:10%;left:72%;width:320px;height:320px;transform:translate(-50%,-50%);background:radial-gradient(ellipse at center,rgba(196,181,253,.05),rgba(167,139,250,.02) 50%,transparent 75%);transition-delay:200ms;animation:bgDrift4 90s ease-in-out infinite} .splash-bg.visible .bg-glow-4{opacity:1}@keyframes bgDrift1{0%,100%{transform:translate(-50%,-40%) scale(1) rotate(0)}33%{transform:translate(-47%,-43%) scale(1.06) rotate(2deg)}66%{transform:translate(-53%,-37%) scale(.94) rotate(-1.5deg)}}@keyframes bgDrift2{0%,100%{transform:translate(-50%,-30%) scale(1) rotate(0)}40%{transform:translate(-53%,-27%) scale(1.08) rotate(-2.5deg)}70%{transform:translate(-47%,-33%) scale(.95) rotate(1.5deg)}}@keyframes bgDrift3{0%,100%{transform:translate(-50%,-50%) scale(1)}50%{transform:translate(-46%,-54%) scale(1.1)}}@keyframes bgDrift4{0%,100%{transform:translate(-50%,-50%) scale(1) rotate(0)}35%{transform:translate(-54%,-46%) scale(1.07) rotate(3deg)}65%{transform:translate(-46%,-54%) scale(.93) rotate(-2deg)}} .splash-bg .core-glow,.splash-bg::before,.splash-bg::after,.bg-glow-3,.bg-glow-4{z-index:0} .splash-noise{position:fixed;inset:0;z-index:1;pointer-events:none;opacity:.05;transform:translateZ(0);backface-visibility:hidden;contain:layout paint style} .splash-noise.visible{opacity:.05} .splash-noise svg{width:100%;height:100%} .splash-particles{position:fixed;inset:0;z-index:2;pointer-events:none;overflow:hidden} .particle{position:absolute;border-radius:50%;opacity:0} .splash-particles.active .particle{animation:particleFloat var(--pd,8s) var(--ease-in-out) infinite alternate,particleBreathe var(--pb,3s) ease-in-out infinite alternate}@keyframes particleFloat{0%{opacity:0;transform:translateY(0) translateX(0)}15%{opacity:.6}50%{transform:translateY(-18px) translateX(8px);opacity:.9}85%{opacity:.6}100%{opacity:0;transform:translateY(-32px) translateX(-6px)}}@keyframes particleBreathe{0%{opacity:1}100%{opacity:.35}} .splash-container{position:relative;z-index:10;width:100%;height:100%;display:flex;flex-direction:column;align-items:center;justify-content:center} .brand-logo-wrap{--logo-h:120px;position:relative;width:auto;height:var(--logo-h);margin-bottom:24px;transform:translateY(0);animation:none}.brand-logo-wrap.logo-breath-active{animation:logoBreath var(--breath-dur,4s) var(--ease-in-out) infinite alternate,logoFloat calc(var(--breath-dur,4s)*1.75) ease-in-out infinite}  .logo-stage{position:relative;width:calc(var(--logo-h,120px)*556/392);height:var(--logo-h,120px);display:inline-flex;align-items:center;justify-content:center;line-height:0} .logo-svg{position:absolute;top:0;left:0;width:100%;height:100%;overflow:visible;z-index:1;opacity:1;pointer-events:none;transform-origin:center center} .logo-svg.done{opacity:1} .stroke-path{stroke-dasharray:1;stroke-dashoffset:1;fill:#22289a;fill-opacity:0}  .flow-svg{position:absolute;top:0;left:0;width:100%;height:100%;overflow:visible;z-index:3;pointer-events:none;opacity:0;transition:opacity var(--t-fade) var(--ease-out)} .flow-svg.active{opacity:1} .flow-clip-g{filter:blur(13px)} .flow-path{fill:none;stroke:url(#flowGrad);stroke-width:860;stroke-linecap:round;stroke-linejoin:round;stroke-dasharray:.52 .48;stroke-dashoffset:1;filter:drop-shadow(0 0 2px rgba(139,92,246,.35))} .brand-title-wrap{position:relative} .brand-title .t-ch{display:inline-block;opacity:0;transform:translate(calc(var(--fx,0px)*.35),14px) scale(.94) rotate(0deg);background-image:linear-gradient(105deg,transparent 20%,rgba(139,92,246,.62) 40%,rgba(196,181,253,.85) 50%,rgba(139,92,246,.62) 60%,transparent 80%),linear-gradient(180deg,#6366f1 0%,#4f46e5 52%,#3730a3 100%);background-size:300% 100%,100% 100%;background-position:125% 0,0 0;background-repeat:no-repeat;-webkit-background-clip:text;background-clip:text;color:transparent;filter:drop-shadow(0 2px 6px rgba(79,70,229,.35));animation:titleInkFlow 2.4s linear calc(var(--gi,0)*-.6s) infinite;transition:opacity var(--t-slow) var(--ease-out),transform 720ms var(--ease-out)} .brand-title-wrap.visible .brand-title .t-ch{opacity:1;transform:translate(0,0) scale(1) rotate(0deg)} .brand-title{font-size:40px;font-weight:700;letter-spacing:.08em;user-select:none;color:transparent} .brand-title:not([data-split]),.login-brand-name:not([data-split]){visibility:hidden!important;color:transparent!important;background:none!important;-webkit-text-fill-color:transparent!important}@keyframes titleInkFlow{0%{background-position:125% 0,0 0}100%{background-position:-25% 0,0 0}} .anim-phase{display:flex;flex-direction:column;align-items:center;transition:opacity var(--t-fade) var(--ease-out),transform var(--t-fade) var(--ease-out)} .anim-phase.hidden{opacity:0!important;transform:translateY(-10px) scale(.98);pointer-events:none} .morph-layer{position:fixed;inset:0;z-index:60;pointer-events:none} .morph-box{position:fixed;transform-origin:top left;will-change:transform}  .anim-phase.morphing .brand-logo-wrap,.anim-phase.morphing .brand-title-wrap{visibility:hidden} .login-card-wrap.morph-measure{opacity:0!important;transform:scale(1) translateY(0)!important;transition:none!important} .login-card-wrap.morph-measure .login-brand{transform:none!important}  .login-card-wrap.morph-measure .login-logo-slot{animation:none!important;transform:none!important;transition:none!important} .login-card-wrap.morph-lock .login-brand{transform:none!important;transition:none!important;animation:none!important} .login-card-wrap.morph-flight .auth-view{visibility:hidden}
 .login-card-wrap.morph-flight .login-brand-line{opacity:0!important} .login-card-wrap.morph-flight .auth-view .st-el{opacity:0!important;transform:translateY(14px)!important;transition:none!important}     .login-card-wrap{position:fixed;z-index:20;contain:layout style;display:flex;align-items:flex-start;justify-content:center;width:100%;height:var(--wrap-h,100vh);padding-top:var(--card-top,0px);pointer-events:none;opacity:0;transform:scale(.92) translateY(16px);transition:opacity var(--t-switch) var(--ease-out),transform var(--t-switch) var(--spring),padding-top var(--t-switch) var(--ease-out)} .login-card-wrap.visible{opacity:1;transform:scale(1) translateY(0);pointer-events:auto} .login-card{position:relative;width:400px;max-width:calc(100vw - 48px);padding:12px 24px 16px;border-radius:0;background:transparent;box-shadow:none;will-change:transform} .login-brand{display:flex;flex-direction:column;align-items:center;gap:22px;margin-bottom:28px} .login-logo-slot{--logo-h:76px;position:relative;display:inline-flex;align-items:center;justify-content:center;width:108px;height:var(--logo-h);line-height:0;animation:none;transform-origin:center center;transition:transform 440ms var(--kb-ease)} .login-logo-slot .logo-stage{height:var(--logo-h)} .login-logo-slot.login-logo-breath-active .logo-stage{animation:loginLogoBreath var(--breath-dur,4s) var(--ease-in-out) infinite alternate} .login-brand-name{font-size:23px;font-weight:800;letter-spacing:.22em;position:relative;left:.11em;user-select:none} .t-lch{display:inline-block;opacity:0;transform:translate(calc(var(--fx,0px)*.35),14px) scale(.94) rotate(0deg);background-image:linear-gradient(105deg,transparent 20%,rgba(139,92,246,.62) 40%,rgba(196,181,253,.85) 50%,rgba(139,92,246,.62) 60%,transparent 80%),linear-gradient(180deg,#6366f1 0%,#4f46e5 52%,#3730a3 100%);background-size:300% 100%,100% 100%;background-position:125% 0,0 0;background-repeat:no-repeat;-webkit-background-clip:text;background-clip:text;color:transparent;filter:drop-shadow(0 2px 6px rgba(79,70,229,.35));animation:titleInkFlow 2.4s linear calc(var(--gi,0)*-.6s) infinite;transition:opacity var(--t-slow) var(--ease-out),transform 720ms var(--ease-out)} .login-card-wrap.visible .login-brand-name .t-lch{opacity:1;transform:translate(0,0) scale(1) rotate(0deg)} .login-brand-line{width:72px;height:2px;border-radius:2px;opacity:.9;background:linear-gradient(90deg,transparent,var(--brand-400) 30%,var(--brand-600) 50%,var(--brand-400) 70%,transparent)} .login-title,.register-title{font-size:24px;font-weight:700;color:var(--gray-900);text-align:center;letter-spacing:.02em;margin-bottom:28px} .register-title{margin-bottom:6px} .register-subtitle{font-size:13px;font-weight:400;color:var(--gray-400);text-align:center;margin-bottom:24px;letter-spacing:.01em} .login-form{display:flex;flex-direction:column;gap:18px} .input-group{position:relative;display:flex;flex-direction:column;gap:6px} .input-shell{position:relative;display:flex;align-items:center} .input-icon,.eye-icon{fill:none;stroke:currentColor;stroke-width:1.8;stroke-linecap:round;stroke-linejoin:round} .input-icon{position:absolute;left:14px;width:18px;height:18px;color:var(--gray-400);pointer-events:none;transition:color var(--t-micro) var(--ease-out)} .input-shell:focus-within .input-icon{color:var(--brand-600)} .input-shell{border-radius:12px;transition:box-shadow var(--t-micro) var(--ease-out)} .input-shell:focus-within{box-shadow:0 0 0 4px rgba(79,70,229,.08)} .input-shell.has-value .input-icon{color:var(--brand-600)} .input-field{width:100%;height:44px;padding:0 14px;font-size:16px;font-weight:400;color:var(--gray-800);background:rgba(255,255,255,.70);border:1px solid var(--gray-200);border-radius:12px;outline:none;transition:border-color var(--t-micro) var(--ease-out),background-color var(--t-micro) var(--ease-out),box-shadow var(--t-micro) var(--ease-out)} .input-field.has-icon{padding-left:44px} .input-field.has-eye{padding-right:44px} .eye-toggle{position:absolute;right:4px;top:50%;transform:translateY(-50%);width:38px;height:38px;display:flex;align-items:center;justify-content:center;border:none;background:transparent;color:var(--gray-400);cursor:pointer;border-radius:9px;-webkit-tap-highlight-color:transparent;opacity:0;pointer-events:none;transition:color var(--t-micro) var(--ease-out),background var(--t-micro) var(--ease-out),opacity var(--t-fast) var(--ease-out)} .input-shell.has-value .eye-toggle{opacity:1;pointer-events:auto} .eye-toggle:hover{color:var(--brand-600);background:rgba(79,70,229,.06)} .eye-toggle:focus-visible{outline:2px solid var(--brand-400);outline-offset:1px} .eye-icon{width:19px;height:19px} .eye-open{display:none} .eye-toggle.show .eye-open{display:block} .eye-toggle.show .eye-shut{display:none} .input-meta{display:flex;align-items:center;justify-content:space-between;gap:8px;min-height:18px} .forgot-link{flex:none;border:none;background:transparent;color:var(--brand-600);font-size:12px;font-weight:500;cursor:pointer;padding:0;letter-spacing:.01em;-webkit-tap-highlight-color:transparent;transition:color var(--t-micro) var(--ease-out)} .forgot-link:hover{color:var(--brand-700);text-decoration:underline} .forgot-link:focus-visible{outline:2px solid var(--brand-400);outline-offset:2px;border-radius:3px} .input-field::placeholder{color:var(--gray-400)} .input-field:hover{border-color:var(--gray-300)} .input-field:focus{border-color:var(--brand-600)}
 .input-field:-webkit-autofill,.input-field:-webkit-autofill:hover,.input-field:-webkit-autofill:focus,.input-field:-webkit-autofill:active{-webkit-box-shadow:0 0 0 1000px rgba(255,255,255,.70) inset,inset 0 0 0 1px var(--gray-200);box-shadow:0 0 0 1000px rgba(255,255,255,.70) inset;background:transparent!important;-webkit-text-fill-color:var(--gray-800);caret-color:var(--gray-800);border-radius:12px;transition:background-color 99999s ease-in-out 0s,border-color var(--t-micro) var(--ease-out)}
 .input-field:-webkit-autofill.has-error{border-color:var(--red-400)}
 .zx-startup-shell{color-scheme:light} .input-field.has-error{border-color:var(--red-400)} .input-field.has-error:focus{border-color:var(--red-500)} .input-error{font-size:12px;color:var(--red-500);min-height:0;max-height:0;overflow:hidden;opacity:0;transition:min-height var(--t-micro) var(--ease-out),max-height var(--t-micro) var(--ease-out),opacity var(--t-fast) var(--ease-out)} .input-error.visible{min-height:18px;max-height:24px;opacity:1} .pwd-meter{display:flex;align-items:center;gap:10px;height:0;margin-top:-6px;opacity:0;overflow:hidden;transition:height 160ms var(--ease-out),opacity 160ms var(--ease-out)} .pwd-meter.visible{height:14px;opacity:1} .pwd-bars{display:flex;gap:4px;flex:1;max-width:150px} .pwd-bars i{height:2px;flex:1;border-radius:2px;background:var(--gray-200);transition:background var(--t-micro) var(--ease-out)} .pwd-meter.lv1 .pwd-bars i:nth-child(1){background:var(--red-400)} .pwd-meter.lv2 .pwd-bars i:nth-child(-n+2){background:#f59e0b} .pwd-meter.lv3 .pwd-bars i{background:var(--green-500)} .pwd-label{font-size:10px;font-weight:500;color:var(--gray-400);letter-spacing:.02em;transition:color var(--t-micro) var(--ease-out)} .pwd-meter.lv1 .pwd-label{color:var(--red-500)} .pwd-meter.lv2 .pwd-label{color:#d97706} .pwd-meter.lv3 .pwd-label{color:#16a34a}@keyframes inputShake{0%{transform:translateX(0)}20%{transform:translateX(-6px)}40%{transform:translateX(5px)}60%{transform:translateX(-4px)}80%{transform:translateX(3px)}100%{transform:translateX(0)}} .input-field.shake{animation:inputShake var(--t-shake) ease-in-out 1} .login-btn-wrap{margin-top:8px;position:relative} .login-btn{display:flex;align-items:center;justify-content:center;width:100%;height:48px;font-size:15px;font-weight:600;color:#fff;background:linear-gradient(135deg,var(--brand-600),var(--brand-700));border:none;border-radius:14px;cursor:pointer;letter-spacing:.03em;box-shadow:0 4px 16px rgba(79,70,229,.25),0 8px 32px rgba(79,70,229,.08),inset 0 1px 0 rgba(255,255,255,.15);transition:transform var(--t-micro) var(--spring),box-shadow var(--t-micro) var(--ease-out);user-select:none;-webkit-tap-highlight-color:transparent;position:relative;overflow:hidden} .login-btn::before{content:'';position:absolute;top:0;left:-100%;width:50%;height:100%;background:linear-gradient(90deg,transparent,rgba(255,255,255,.12) 50%,transparent);transition:left 400ms var(--ease-in-out)} .login-btn::after{content:'';position:absolute;top:0;left:-160%;width:45%;height:100%;background:linear-gradient(90deg,transparent,rgba(255,255,255,.13) 50%,transparent);transform:skewX(-18deg);animation:btnSweep 5.6s var(--ease-in-out) infinite;pointer-events:none} .login-btn.loading::after,.login-btn.success::after{display:none}@keyframes btnSweep{0%,58%{left:-160%}86%,100%{left:170%}} .login-btn:hover::before{left:150%} .login-btn:hover{box-shadow:0 6px 24px rgba(79,70,229,.32),0 12px 48px rgba(79,70,229,.10)} .login-btn:active{transform:scale(.97);box-shadow:0 2px 8px rgba(79,70,229,.20)} .login-btn:focus-visible{outline:2px solid var(--brand-400);outline-offset:3px} .login-btn.loading{pointer-events:none;opacity:.85} .login-btn.success{background:linear-gradient(135deg,var(--green-500),#16a34a);pointer-events:none} .login-btn-text{display:inline-flex;align-items:center;gap:8px;transition:opacity var(--t-fast) var(--ease-out),transform var(--t-fast) var(--spring)} .login-btn-text.hide{opacity:0;transform:scale(.9)} .btn-arrow{display:inline-block;width:0;height:0;border-top:4px solid transparent;border-bottom:4px solid transparent;border-left:6px solid rgba(255,255,255,.75);margin-left:2px;transition:transform var(--t-micro) var(--spring)} .login-btn:hover .btn-arrow{transform:translateX(3px)} .btn-spinner{display:none;width:18px;height:18px;border:2px solid rgba(255,255,255,.30);border-top-color:#fff;border-radius:50%;animation:btnSpin .7s linear infinite} .login-btn.loading .btn-spinner{display:block}@keyframes btnSpin{to{transform:rotate(360deg)}} .btn-check{display:none;width:20px;height:20px;position:relative} .login-btn.success .btn-check{display:block} .btn-check::after{content:'';position:absolute;top:50%;left:50%;width:8px;height:14px;transform:translate(-50%,-60%) rotate(45deg);border:2.5px solid #fff;border-top-color:transparent;border-left-color:transparent;animation:checkDraw 300ms var(--spring) 1 forwards}@keyframes checkDraw{0%{opacity:0;transform:translate(-50%,-60%) rotate(45deg) scale(.3)}100%{opacity:1;transform:translate(-50%,-60%) rotate(45deg) scale(1)}} .login-footer{margin-top:24px;display:flex;flex-direction:column;align-items:center;gap:10px} .login-switch-wrap{margin-top:16px;text-align:center;font-size:13px;color:var(--gray-400)} .login-switch-link{color:var(--brand-600);font-weight:500;cursor:pointer;background:none;border:none;font-size:13px;padding:2px 4px;border-radius:6px;transition:color var(--t-micro) var(--ease-out),background var(--t-micro) var(--ease-out)} .login-switch-link:hover{color:var(--brand-700);background:var(--brand-50)} .register-footer{margin-top:18px;display:flex;flex-direction:column;align-items:center;gap:8px} .auth-view{transition:opacity var(--t-switch) var(--ease-out),transform var(--t-switch) var(--spring)} .auth-view.hidden-view{opacity:0;transform:translateY(8px);pointer-events:none;position:absolute;top:auto;bottom:auto;left:0;right:0} .auth-view.active-view{opacity:1;transform:translateY(0);pointer-events:auto;position:relative} .toast{position:fixed;top:32px;left:50%;transform:translateX(-50%) translateY(-12px);z-index:1000;padding:10px 22px;font-size:13px;font-weight:500;color:var(--gray-700);background:rgba(255,255,255,.82);backdrop-filter:blur(20px) saturate(180%);border-radius:12px;box-shadow:inset 0 1px 0 rgba(255,255,255,.60),0 4px 20px rgba(0,0,0,.06);border:1px solid rgba(255,255,255,.40);opacity:0;pointer-events:none;transition:opacity var(--t-enter) var(--ease-out),transform var(--t-enter) var(--spring)} .toast.visible{opacity:1;transform:translateX(-50%) translateY(0);pointer-events:auto} .toast-icon{display:inline-block;margin-right:6px;vertical-align:middle;position:relative;top:-1px} .login-card.success-transition{animation:cardSuccessScale 400ms var(--spring) 1 forwards}@keyframes cardSuccessScale{0%{transform:scale(1);opacity:1}50%{transform:scale(1.02);opacity:1}100%{transform:scale(.98);opacity:0}}  .login-card .st-el{opacity:1;transform:translateY(0);transition:opacity var(--t-enter) var(--ease-out),transform 440ms cubic-bezier(.4,0,.2,1);transition-delay:var(--sd,0ms)} .login-card .input-group.st-el{--sd:var(--input-sd)!important} .login-card-wrap.visible .login-card .active-view .st-el,.login-card-wrap.visible .login-card>.login-brand.st-el{opacity:1;transform:translateY(0)} .login-btn.success{animation:btnSuccessGlow 700ms var(--ease-out) 1}@keyframes btnSuccessGlow{0%{box-shadow:0 4px 16px rgba(34,197,94,.30),0 0 0 0 rgba(34,197,94,.35)}100%{box-shadow:0 4px 16px rgba(34,197,94,.25),0 0 0 14px rgba(34,197,94,0)}}@media(prefers-reduced-motion:reduce){/* #ifndef MP-WEIXIN */
*,*::before,*::after{animation-duration:.01ms!important;animation-iteration-count:1!important;transition-duration:.01ms!important}
/* #endif */ .logo-svg{display:none!important} .flow-svg{opacity:0!important} .splash-particles{display:none!important} .brand-title .t-ch,.login-brand-name .t-lch{transition-delay:0ms!important} .login-card .st-el{transition-delay:0ms!important}}@media(max-width:720px){.brand-title{font-size:30px} .brand-logo-wrap{--logo-h:96px}}

.login-card-wrap.kb-smooth .input-group,
.login-card-wrap.kb-smooth .login-btn-wrap,
.login-card-wrap.kb-smooth .login-footer{transform:translateY(var(--kb-shift,0px))!important;transition:transform 280ms var(--kb-ease)!important}
.login-card-wrap.kb-smooth .login-brand,
.login-card-wrap.kb-smooth .login-title,
.login-card-wrap.kb-smooth .register-title,
.login-card-wrap.kb-smooth .register-subtitle{transition:opacity 220ms var(--ease-out)!important}
.login-card-wrap.kb-open .login-brand,
.login-card-wrap.kb-open .login-title,
.login-card-wrap.kb-open .register-title,
.login-card-wrap.kb-open .login-card .auth-view .login-brand,.login-card-wrap.kb-open .login-card .auth-view .login-title,.login-card-wrap.kb-open .login-card .auth-view .register-title,.login-card-wrap.kb-open .login-card .auth-view .register-subtitle{opacity:0!important;transition:opacity 220ms var(--ease-out) 40ms!important}
.login-card-wrap.kb-open .login-card .st-el{opacity:1!important;animation:none!important;transition-delay:0ms!important}
.login-card-wrap.kb-smooth .login-card .st-el{transition-delay:0ms!important;transition-timing-function:var(--kb-ease)!important}
.login-card-wrap.kb-smooth .login-logo-slot{transition-timing-function:var(--kb-ease)!important}
.login-card-wrap.kb-open .auth-view{visibility:visible!important}
@keyframes logoBreath{0%{transform:translateY(3px)}100%{transform:translateY(-3px)}}@keyframes logoFloat{0%,100%{transform:translateX(0)}50%{transform:translateX(2px)}}@keyframes loginLogoBreath{0%{transform:translateY(2px)}100%{transform:translateY(-2px)}}


@media(max-width:720px){
  
  .zx-startup-shell{height:100%;height:100dvh;overflow:hidden;overscroll-behavior:none}
  
  .brand-title{white-space:nowrap!important}
  .brand-title .t-ch{white-space:nowrap!important;display:inline-block!important}
  .login-brand-name{white-space:nowrap!important}
  .login-brand-name .t-lch{white-space:nowrap!important;display:inline-block!important}
  
  .brand-title{font-size:clamp(22px,7.5vw,30px)!important;letter-spacing:.04em!important}
  .login-brand-name{font-size:clamp(17px,5.6vw,23px)!important;letter-spacing:.16em!important}
  
  .splash-container .brand-logo-wrap{--logo-h:clamp(82px,24vw,96px)!important;margin-bottom:22px!important}
  
  .splash-container .anim-phase{transform:translateY(-40px)!important}

  
  .login-card{margin-top:-44px!important}
  
  .login-logo-slot{--logo-h:58px!important;width:84px!important;height:58px!important}
  .login-brand{gap:14px!important;margin-bottom:26px!important}
  .login-logo-slot svg,.brand-logo-wrap svg{width:100%!important;height:100%!important}
  
  .login-title{margin-bottom:22px!important;font-size:22px!important}
  
  .register-title{margin-bottom:6px!important;font-size:22px!important}
  .register-subtitle{margin-bottom:20px!important}
  .login-form{gap:16px!important}#registerView .login-form{gap:13px!important}#registerView .login-btn-wrap{margin-top:13px!important}
}


/* #ifndef MP-WEIXIN */
.eye-toggle .eye-open{display:none!important}
.eye-toggle.show .eye-open{display:block!important}
.eye-toggle.show .eye-shut{display:none!important}
/* #endif */
</style>
