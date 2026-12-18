# Kindle Footnote No-Flash

> 消除 Kindle Paperwhite 5（固件 5.16 ~ 5.19+）原生阅读器点击脚注/底部弹窗时的**全屏黑闪**与**卡顿掉帧**，保留原生阅读器体验，零修改系统分区。
>
> *Eliminate full-screen black flashing (`FAST_FULL` / GC16) when opening or closing footnote popups in the stock Kindle reader (`KPPMainApp`) on jailbroken Kindles, via a non-destructive runtime `mount --bind` KUAL extension.*

---

## 一、为什么 Kindle 点击脚注会全屏黑闪？

在搭载新阅读器架构（`KPPMainApp` / `com.lab126.krpp`）与 MediaTek `hwtcon` 驱动的 Kindle（如 Paperwhite 5 / 11 代，已实测固件 **5.19.2**）上，窗口管理器 `winmgr`（定制版 AwesomeWM）通过 `/etc/xdg/awesome/lab126_ligl.lua` 中的 `ligl_set_trigger()` 统一调度屏幕刷新波形。

不同阅读操作向 `winmgr` 下发的刷新参数如下：

| 阅读操作 | `triggerType` | `flashFid` | `flags` | 实际执行的波形 |
| :--- | :---: | :---: | :---: | :--- |
| 正常翻页（前/后） | `0` (`CLIENT_NEXT_DRAW`) | `18` | `4` / `8` | `FLASH_MODE.WIPE`（无闪翻页） |
| 局部无闪刷新 | `0` (`CLIENT_NEXT_DRAW`) | `19` | `0` | `FLASH_MODE.REAGL`（无闪 16 级灰阶） |
| 视图切换 / PageFlip | `2` (`CLIENT_SIGNAL`) | `0` | `0` | `FLASH_MODE.NONE`（自动局刷） |
| **脚注底部弹窗（打开 & 关闭）** | **`0` (`CLIENT_NEXT_DRAW`)** | **`1`** | **`0`** | **`FLASH_MODE.FAST_FULL`（全屏黑闪 GC16）** |

每次点击脚注弹出底部小窗、以及点击空白处关闭小窗时，`KPPMainApp` 都会主动下发整屏矩形（如 `1236x1648`）+ `flashFid=1`（`FAST_FULL`）。`lab126_ligl.lua` 收到后会先调用 `liglPause()` 暂停屏幕刷新并启动 `T0` 计时器，再执行整屏黑闪 GC16 刷新——这就是**既全屏黑闪又明显慢几帧**的根因。

---

## 二、优化原理与两种模式

本工具作为 KUAL 扩展运行，**不修改只读根分区，不包含任何亚马逊闭源源码**。启用时在设备端实时读取本机 `/etc/xdg/awesome/lab126_ligl.lua`，动态注入几行精准拦截逻辑到内存 `/tmp/footnote_noflash_ligl.lua`，再通过 `mount --bind` 临时覆写并安全重启 `x` 与 `lab126_gui`。

拦截条件严格限定为：
- 窗口名包含 `ID:com.lab126.krpp`（仅针对原生阅读器）
- `triggerType == TRIGGER_TYPE_CLIENT_NEXT_DRAW` (`0`)
- `flashFid == 1` (`FAST_FULL`)
- `flags == nil or flags == 0`

不会影响正常翻页动画、锁屏屏保、深色模式切换或设置菜单。

提供 **2 档模式** 可随时切换：

| 模式 | 策略 | 视觉与速度表现 | 推荐场景 |
| :--- | :--- | :--- | :--- |
| **Mode A: REAGL Flashless（推荐）** | 将 `flashFid` 从 `1` 降级为 `19`（`FLASH_MODE.REAGL`） | **彻底去掉全屏黑闪**，采用无闪 16 级灰阶高质量波形，弹窗关闭后残影极轻，响应显著加快 | 日常主力阅读首选 |
| **Mode B: Fast Skip** | 直接 `return` 跳过本次全刷 trigger，不触发 `liglPause()` | **零黑闪 + 零停顿**，交给 Xorg/LIGL 自动局刷，速度最快；关闭弹窗后底栏边缘可能留极浅残影（翻页即消） | 追求极致响应速度 |

---

## 三、适用条件与安装方法

### 前置条件
- 已越狱的 Kindle（已实测 **Kindle Paperwhite 5 / 固件 5.19.2**，理论上兼容同样使用 `KPPMainApp` + `lab126_ligl.lua` 的 5.16 ~ 5.19+ 固件）
- 已安装 **KUAL**

### 安装步骤
1. 下载本仓库，将 `extensions/footnote-noflash` 整个文件夹拷贝到 Kindle 根目录的 `extensions/` 下（最终路径为 `/mnt/us/extensions/footnote-noflash/`）。
2. 安全弹出 Kindle 并拔掉数据线。
3. 打开 **KUAL → `Footnote No-Flash`**，选择需要的模式：
   - **`1. Mode A: REAGL Flashless (Rec)`**：开启 REAGL 无闪模式（推荐）
   - **`2. Mode B: Fast Skip (No Pause)`**：开启极速跳过模式
   - **`3. Restore Stock Original`**：一键恢复原厂行为
   - **`4. Show Current Status`**：查看当前是否激活及所处模式
4. 点击模式后屏幕底部会提示 `Applying [...], reloading UI (~15s)...`，请**静候约 15 秒**，脚本会依次安全重启 `lab126_gui` 与 `x` 并自动回到书架主页。
5. 打开任意带脚注的书籍，点击脚注即可体验无全屏黑闪弹出。

---

## 四、耗电与性能影响说明

本扩展采用的“运行时动态补丁”**不会增加日常阅读或待机的电量消耗**，具体拆解如下：

1. **零后台常驻进程**：动态补丁仅在你于 KUAL 中点击切换模式的那一瞬间执行一次 `awk`（处理约 95KB 的 `lab126_ligl.lua`，耗时毫秒级），重载完成并回到书架后脚本进程即彻底退出，无任何后台守护进程、定时轮询或休眠唤醒锁（wake lock）。
2. **运行态与静态补丁完全等价**：挂载生效后，AwesomeWM 内存中加载的 Lua 代码与手动静态修改版逐字节一致；日常翻页时仅多一次纳秒级 `if` 短路判断，待机功耗无差异。
3. **点击脚注时反而减少 E-Ink 驱动功耗**：原厂 `FAST_FULL`（全屏 GC16 黑闪）需要驱动整块屏幕像素进行高压黑/白反转脉冲（约 450~600ms）；降级为 `REAGL` 或 `Fast Skip` 后省去了整屏黑闪脉冲，单次点击脚注的墨水屏驱动开销更低。
4. **唯一的一次性开销**：仅在 KUAL 点击切换模式时，会执行一次 `lab126_gui` + `x` 重启（约 15 秒一次性 CPU 峰值，静态/动态方案均需要，并非动态补丁特有）。

---

## 五、安全性与说明

- **零变砖风险**：全程不执行 `mntroot rw`，绝不写入根分区 `/`。补丁文件仅存在于内存 `/tmp/`，通过 `mount --bind` 临时生效，**不占用 `/mnt/us`（插拔 USB 无冲突）**。
- **重启自动还原**：由于采用内存临时挂载，重启 Kindle 后会自动 100% 回到原厂状态（重启后如需再次生效，打开 KUAL 点一下即可）。
- **语法自检**：若设备装有 KOReader，脚本会在挂载前调用 `luajit` 的 `loadfile()` 对动态生成的 Lua 做语法校验，不通过则自动中止，不触碰系统 UI。
- **运行日志**：每次执行均会在 `/mnt/us/extensions/footnote-noflash/run.log` 记录详细步骤与退出码，便于排查问题。

---

## 六、开源协议

本项目基于 [MIT License](./LICENSE) 开源。本仓库仅包含原创 Shell / KUAL 配置脚本，不包含任何 Amazon / Lab126 专有固件文件。
