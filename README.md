# Gift Exchange for Telegram iOS

Choose a collectible on a friend's profile and tap **Offer Exchange**. Pick what to give and what to receive. Your friend can accept, decline or send a counteroffer. Both sides see a receipt when the exchange is complete.

[![Gift Exchange concept preview](Media/preview.jpg)](Media/demo.mp4)

[Watch the concept demo (32 s, 60 fps)](Media/demo.mp4) / [29 screenshots](Screenshots/README.md) / [Telegram iOS patch](gift-exchange.patch)

## Try it in Xcode

Open [GiftExchange.xcodeproj](Native/GiftExchange.xcodeproj), choose an iPhone simulator with iOS 15 or later and run **GiftExchange**.

1. Open Luna's Heart Locket and select a gift to offer.
2. Tap **Review Offer**, then **Send Offer**.
3. Choose **View as Luna**. Accept the offer and confirm the exchange.
4. Tap **View My Gifts** to check the updated collection.

The app uses two sample accounts on one device. The video and screenshots show the interactive prototype. The Swift interface differs in layout. Live delivery and transfers require Telegram's backend.

## Apply the patch

Save [gift-exchange.patch](gift-exchange.patch) next to a [Telegram-iOS checkout at 4334a02](https://github.com/TelegramMessenger/Telegram-iOS/tree/4334a025cfdfcbf10ed5d98d5f07914797e7c19f). From the checkout, run

```sh
git apply --check ../gift-exchange.patch
git apply ../gift-exchange.patch
```

The patch adds **Offer Exchange** to the gift menu. On device, the host app must provide the exchange editor.

---

Independent concept by [@dev_angel_7553](https://t.me/dev_angel_7553). Collectible artwork via [Gift Changes](https://cdn.changes.tg/gifts/). Icons and chat background from [Telegram iOS](https://github.com/TelegramMessenger/Telegram-iOS) and [Telegram](https://github.com/Ajaxy/telegram-tt/blob/master/src/assets/pattern.svg). Artwork belongs to its respective creators.
