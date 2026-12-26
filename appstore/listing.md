# App Store: готовые тексты и ответы

Всё, что App Store Connect спрашивает для версии 1.0. Тексты на английском, как само приложение.
Длина полей проверена скриптом `appstore/check.py`.

## Поля

**Name** (до 30)

    Cliffzy: Short Drama Series

**Subtitle** (до 30)

    Vertical episodes, big twists

**Promotional text** (до 170)

    Swipe into a new story. The first episodes of every series are free, and VIP opens the rest.

**Keywords** (до 100)

    mini,vertical,romance,billionaire,tv,love,story,binge,reel,soap,fantasy,movie,watch,episode,short

**Description** (до 4000)

    Cliffzy is a home for short drama series made for your phone. Episodes are vertical, last about a minute or two, and end right where you need the next one.

    HOW IT WORKS
    • Open the app and the first episode is already playing. No sign-up.
    • Swipe up for another series, or keep watching the one you like.
    • The first episodes of every series are free.

    MADE FOR WATCHING ON THE GO
    • Picks up at the second where you stopped
    • Speed from 1x to 2x
    • My List and history in one place
    • Search and genres

    CLIFFZY VIP
    VIP opens every episode of every series in the app. It is an auto-renewing weekly subscription. The price is shown in the app before you buy. Payment is charged to your Apple Account. The subscription renews automatically unless you cancel at least 24 hours before the end of the current period. Manage or cancel it in your Apple Account settings.

    Terms of Use: https://cliffzy-api.onrender.com/ios/terms
    Privacy Policy: https://cliffzy-api.onrender.com/ios/privacy
    Support: support@buzzard.world

**Privacy Policy URL**: https://cliffzy-api.onrender.com/ios/privacy
**Category**: Entertainment

Ссылки `/ios/…` заработают после вливания PR сервера.

## Подписка

| Поле | Значение |
| --- | --- |
| Группа | Cliffzy VIP |
| Product ID | `com.cliffzy.vip.weekly` |
| Срок и цена | 1 week, $2.99 (решение Андрея 2026-12-23) |
| Display name | VIP Weekly |
| Description | Every episode of every series |
| Billing Grace Period | включить, сервер её учитывает |
| Server notifications (V2), production и sandbox | https://cliffzy-api.onrender.com/v1/billing/apple/notifications |

## App Review notes

    No sign-in is needed: the app creates an anonymous account on first launch.
    To see the paywall: open any series, tap Episodes, tap an episode with a lock.
    VIP is an auto-renewable subscription (com.cliffzy.vip.weekly). Our server accepts sandbox purchases.
    Restore Purchases and Delete Account are on the Profile tab.

Если Apple спросит о правах на сериалы, приложить договоры. Без подтверждённых прав сериал в версию не входит.

## App Privacy

Данные связаны с анонимным аккаунтом, для слежки не используются: **User ID**, **Purchase History**,
**Product Interaction** (какие серии смотрели). Цель у всех App Functionality. Совпадает с `PrivacyInfo.xcprivacy`.

## Возрастной рейтинг

Отвечать по самым жёстким сценам сериалов: в кадрах есть ненормативная лексика (Eternal Flame). Рейтинг Apple считает
сам по ответам; он может выйти выше 13+, которые указаны в Terms.

## Скриншоты

Нужен один набор для iPhone 6,9 дюйма. Снимать с сериалами, права на которые подтверждены.
