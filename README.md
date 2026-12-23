<div align="center">

<img src="assets/banner.svg" alt="Fruit Raid Hop" width="100%">

<img src="assets/tagline.svg" alt="Săn trái, cất rương, đổi server. Trái ngon thì giữ, trái thường thì đi Raid." width="760">

<a href="https://github.com/ctquang/fruit-raid-hop/blob/main/fruit_raid_hop.lua"><img src="assets/btn-pc.svg" alt="Bản PC đầy đủ" width="230"></a>
<a href="https://github.com/ctquang/fruit-raid-hop/blob/main/fruit_hop.lua"><img src="assets/btn-fh.svg" alt="Bản FH nhẹ" width="230"></a>
<a href="https://github.com/ctquang/fruit-raid-hop/releases/latest"><img src="assets/btn-release.svg" alt="Release mới nhất" width="230"></a>

</div>

## Chạy nhanh

Bản PC đầy đủ — săn trái + Raid + Telegram:

```lua
loadstring(game:HttpGet("https://raw.githubusercontent.com/ctquang/fruit-raid-hop/main/fruit_raid_hop.lua"))()
```

Bản FH nhẹ, chỉ săn trái — hợp cloud phone:

```lua
loadstring(game:HttpGet("https://raw.githubusercontent.com/ctquang/fruit-raid-hop/main/fruit_hop.lua"))()
```

Muốn nhận báo Telegram thì set trước khi chạy, token để ở máy mình thôi, đừng sửa thẳng vào file rồi share:

```lua
getgenv().FRUIT_CFG = {
    TelegramBotToken = "token-cua-ban",
    TelegramChatID = "chat-id-cua-ban",
}
```

## Hai bản khác nhau chỗ nào

| File | Bản | Làm gì | Hợp với |
|---|---|---|---|
| `fruit_raid_hop.lua` | **PC1.16** | Săn trái, cất rương, tự đi Raid, báo Telegram | PC, treo lâu |
| `fruit_hop.lua` | **FH1.0** | Chỉ săn trái, cất rương, đổi server | Cloud phone, máy yếu |

## Nó chạy kiểu gì

- Ưu tiên server có báo trái mới, tin cũ quá 90 giây là bỏ. Không có báo nào ngon thì hop server thường.
- Nhặt trái xong cất rương. Bản PC gặp trái trên 2M Beli thì giữ lại và dừng hop.
- Xa quá thì dùng Portal C hoặc cổng Sea 3 cho nhanh, gần thì bay thẳng.
- Tới lượt Raid (Sea 2/3): thử mua chip và bấm nút Raid từ xa trước, không ăn mới bay tới phòng Raid như cũ.
- Hop xong tự nạp lại bản mới nhất từ GitHub, chống chạy trùng, có bảng trạng thái kéo thả được và log để soi lỗi.
- Telegram báo trái nhặt được, cất được hay trùng — không set cũng chạy bình thường.

## Cấu hình hay chỉnh

Set qua `getgenv().FRUIT_CFG` như trên, khỏi sửa file:

| Mục | Mặc định | Ý nghĩa |
|---|---|---|
| `KeepFruitAbovePrice` | `2000000` | Trái trên giá này thì giữ, dừng hop (bản PC) |
| `RaidChip` | `"Flame"` | Chip Raid muốn mua, hoặc `"Auto"` |
| `WeaponType` | `"Melee"` | Vũ khí đánh Raid: Melee / Sword / Blox Fruit / Gun |
| `RemoteRaid` | `true` | Thử Raid từ xa trước khi bay tới phòng |
| `UsePortalC` | `true` | Dùng chiêu C Portal khi đi xa |
| `MinPlayers` / `MaxPlayers` | `2` / `10` | Né server quá vắng hoặc gần đầy |

**Changelog:** · mới nhất 23/12/2026

```
+ PC1.16 — Portal C ổn định hơn (mastery, input, điểm đến)
+ PC1.14 — Khởi động, chọn server nhanh hơn, UI nhẹ hơn
+ PC1.13 — RemoteRaid: mua chip + bấm Raid từ xa
+ PC1.12 — Portal C theo đúng bảng đảo Gateway
+ PC1.11 — Tự bật Buso, FastAttack, Kill Aura trong Raid
```

## Lưu ý nhỏ

- Chỉ chạy ở Sea 1, 2, 3. Raid chỉ có ở Sea 2/3.
- Sau mỗi lần hop script tự nạp bản mới nhất trên GitHub, nên sửa file local sẽ bị bản trên này đè.
- Đừng share bản đã điền token Telegram.
- Dùng executor/script luôn có rủi ro ban. Tự cân nhắc trước khi chạy acc chính.

---

<div align="center">

Làm bởi [ctquang](https://github.com/ctquang) · Hỗ trợ bởi <img src="https://upload.wikimedia.org/wikipedia/commons/0/04/ChatGPT_logo.svg" width="16" height="16" alt="ChatGPT"> ChatGPT, <img src="https://cdn.simpleicons.org/googlegemini/8e75b2" width="16" height="16" alt="Gemini"> Gemini và <img src="https://cdn.simpleicons.org/claude/d97757" width="16" height="16" alt="Claude"> Claude

</div>
