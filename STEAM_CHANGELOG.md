[h1]Minidoracat Safehouse for B42 42.23.0-0.22.0[/h1]
[i]2026-12-22[/i]

[b]English summary[/b]
[list]
[*] Servers can now hold up to 384 safehouses (was 256), and the server-wide member list doubled. If your server was full, players can create safehouses again after updating.
[*] When the whole server is full, the game now says so, and explains that renting more slots won't make room.
[*] Admins can see server-wide usage on the Status tab of the admin panel, and online admins get one reminder at 90% and one at 100%.
[*] Fixed: on servers with very many abandoned safehouses, the release records could fill up and block everyone from creating, redrawing or upgrading. Old records are now cleared every minute.
[*] Less safehouse data is sent when you log in and during the check every 10 minutes: normally just a small fingerprint and the owner names, not the full lists.
[/list]

[h3]🔄 變更[/h3]
[list]
[*] [b]全服可以容納更多安全屋[/b]：整個伺服器的安全屋間數上限從 256 間提高到 384 間，分享名單的總量也提高一倍。原本滿了的伺服器，更新後就能再建立。
[*] [b]全服滿了會寫清楚原因[/b]：整個伺服器的安全屋間數滿了，建立時會說明多租名額也不會多出空位；釋出紀錄滿了則另外寫，並提示過一分鐘再試。
[*] [b]登入時要傳的安全屋資料變少[/b]：玩家登入後，以及之後每 10 分鐘核對一次時，平常只傳一小筆摘要，需要修正時才上傳整份安全屋清單；查屋主名時也只下載名字。安全屋越多的伺服器，省得越多。
[*] [b]管理員看得到全服用量[/b]：管理員面板「狀態」頁多了「全服用量」，列出安全屋間數、成員名單、釋出紀錄的目前值和上限。用到 90% 和 100% 時，會各提醒線上的管理員一次。
[/list]

[h3]🔧 修正[/h3]
[list]
[*] [b]伺服器累積太多釋出紀錄時，全服都不能新建[/b]：放棄過很多安全屋的伺服器，現在每分鐘都會清出位置，玩家可以照常建立、重新框選和升級。
[/list]
