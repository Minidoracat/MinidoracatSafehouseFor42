[h1]Minidoracat Safehouse for B42 42.22.2-0.20.0[/h1]
[i]2026-12-12[/i]

[b]English summary[/b]
[list]
[*] The create panel now shows its steps, lists any failed checks at the top, and lets you create right after the check passes without an extra confirm page.
[*] The safehouse manager opens with a status card that says what to do next, and the overview is split into two columns with buttons on their own rows.
[*] On the members page, the edit card stays at the bottom and lists which permissions will be added or removed before you apply.
[*] The slots window shows one card per tier with prices, Buy and Rent buttons, and your leases listed inside the card.
[*] Admins get a new Status page for server settings checks, and pages with unapplied changes are marked; Reload asks before discarding them.
[*] Renting a slot no longer charges you under changed period terms; you are asked to review the new terms first.
[/list]

[h3]🔄 變更[/h3]
[list]
[*] [b]建立安全屋的面板重新排版[/b]：最上面多了「1 框選 > 2 預檢 > 3 確認」，看得出走到哪一步；框選時面積、外框、塊數排成「目前／上限」表，超過的那一格標紅；按鈕分成兩排，〔取消〕固定在右邊。
[*] [b]預檢沒過的項目排在最上面[/b]：沒過的項目、原因、怎麼改和地上標紅的意思集中在最上面的紅框裡；通過的收成「其他 N 項通過」一列，按〔展開〕才逐項列出。
[*] [b]預檢通過就能直接建立[/b]：預檢全部通過時，同一頁就能填名稱、看到會用掉哪張地契，按一次〔建立〕（升級是〔升級〕、重新框選是〔改用新範圍〕）就送出，不必再多按一次進確認頁。按〔取消〕或 Esc 直接回到開頭。
[*] 面板變高時不會再超出螢幕底部。
[*] [b]管理視窗的概覽重新排版[/b]：
[list]
[*] 最上面是一張狀態卡，寫目前狀態和接下來該做什麼，〔詳細〕也在卡裡。
[*] 基本資料分成兩欄，多一列「分享給幾人」。
[*] 閒置收回、重生點、範圍這三列的按鈕就放在各自那一列。還能重新框選幾次，改寫在「範圍」那一列。
[*] 〔放棄安全屋〕／〔離開〕移到最下面一條分隔線之後。
[/list]
[*] [b]管理視窗上方的按鈕分出主次[/b]：〔建立安全屋〕排最左，是唯一一顆主要按鈕；〔重新整理〕只剩圖示，排最右。
[*] [b]成員與分享頁的修改區改成一張卡[/b]：
[list]
[*] 有選人時，這張卡固定在頁面底部。
[*] 卡標題旁直接寫出這次會加上、拿掉哪些權限。
[*] 〔套用〕在左邊，〔停止分享〕在右邊，比較不會按錯。
[*] 名單裡不能勾的人改成顯示鎖頭。
[/list]
[*] [b]名額視窗改成一級一張卡[/b]：每張卡的標題寫等級、已有幾間、最多幾間，右邊寫這一級的最大面積；價格寫在左邊，〔買斷〕〔租用〕按鈕靠右。有租約的等級直接在卡裡列出租約，不必再按〔租約〕展開；某一級讀不到租約時只有那一級寫原因並給〔重試〕。視窗高度跟著內容變，最高到螢幕高。
[*] [b]管理員面板多一頁「狀態」[/b]：伺服器設定檢查、〔修正伺服器設定〕、逐項套用建議、資料遷移與需要處理的安全屋都搬到這一頁；有必要設定沒填時，頁籤會標「(!)」。規則頁最上方只留一行檢查結果和〔查看狀態〕。
[*] [b]規則頁分成幾張卡[/b]：間距與範圍、分享與保留、閒置收回、地面範圍、物品搜尋、殭屍各一張；面板夠寬時分左右兩欄，不夠寬時排成一欄。
[*] [b]改了還沒套用的設定看得到[/b]：規則、地契、排除、付費頁有改動還沒按〔套用變更〕時，頁籤會加「·」，底列寫「未套用 N 項」。還有未套用的改動時按〔重新載入〕會先問一次，免得誤按就丟掉剛填的設定。
[*] [b]韓文把「임대」改成「대여」[/b]：玩家租用名額時用「대여」較自然。
[/list]

[h3]🔧 修正[/h3]
[list]
[*] [b]租用名額時，服主剛改了每期天數也不會照新條件扣款[/b]：在名額視窗按〔租用〕或〔續租〕確認後，如果服主同時改了每期天數（價格沒變），之前會照新天數直接扣款；現在會停下來說明條件變了、沒有扣款，請看過新條件再付。購買閒置保險也一樣會核對天數。
[*] [b]停止分享與離開安全屋的確認框會提醒陣營分享[/b]：這間安全屋也分享給陣營時，確認框會註明：仍在那個陣營裡的人照樣有陣營給的權限，停止分享個人或自己離開都不會影響這點。
[*] [b]放棄安全屋的確認框寫出是哪一間[/b]：第一列寫名稱、編號、等級和左上角座標，有同名的安全屋時不會放錯。
[*] [b]閒置保險寫清楚是同一級共用[/b]：購買時會說明這份保險適用你所有同一級的安全屋，不只眼前這間。德文、俄文的〔保險〕按鈕也不再和〔續租〕同名。
[*] [b]免費建立模式的說明改正[/b]：建立面板與管理視窗原本寫「免費」，其實每間仍占用一個 1 級名額，免費名額用完時會改用付費名額；現在照實寫。
[/list]
