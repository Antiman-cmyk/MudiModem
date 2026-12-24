# 待办

2026-12-24 从旧会话的聊天记录里整理出来的：只收当时提过、但代码和文档里都没有落下来的内容。
做完一条删一条；需要长期保留的事实，做的时候移到对应的文档里。

标记沿用 `docs/audit-2026-11-02.md`：🟢 在源码里确认过 · 🟡 读镜像或二进制得出，写进正式文档前再核对一次 ·
🔴 只有真机能回答。

**从哪里开始：**
1. §1 的前两条 bug。自更新会骗用户；`verify.sh` 不修好，真机核对没法自动跑。两条都不需要真机。
2. 连上 Mudi 后做 §2，结果直接写回对应的文档。
3. §4 是纯文档，顺手就能清掉；§3 和 §5 按需要挑。

开发环境看 `CLAUDE.md` 的 Commands，在 Windows 上另见 §6。发版步骤在 §4。

## 1. Bug（都还没修）

- **自更新没下载成功也报成功** 🟢 已复现。`src/sbin/mudimodem-selfupdate` 跑的是
  `curl -fsSL …/install.sh | sh`，管道的返回值是 `sh` 的，`sh` 收到空输入返回 0。连不上、404、脚本只下载了开头
  两行，三种情况都写出 `"ok":true`；页面（`src/web/main/config.js` `pollUpdate`）随即显示"已更新到 vX"并收起
  更新按钮，路由器上其实什么都没装。
  - 改法：先下载到临时文件，curl 成功才执行；`install.sh` 的主体包成函数，在最后一行调用，防止只执行半截。
  - `test/selfupdate.test.sh` 补上这三种情况（现在只测了命令本身返回非零）。
- **`tools/verify.sh` 在 3.x 上第 0b 步必然失败** 🟢 它要求 `/usr/lib/mudimodem/cellular_compat.py` 存在，而 3.0 的安装器
  会把这个文件删掉（`RETIRED_FILES`），现在装的是 `cellular_compat.lua`。后面的步骤因此都跑不到。改成检查 `.lua`，
  再把其余步骤过一遍（第 14 步的 `collectd.sock` 等说法也是 2.x 的）。修好之前，下面的真机核对只能逐条手动做。
- **路由器时钟往回拨后，闪存备份会停住**，直到时间重新走过原来的位置 🟢
  （`src/lib/mudimodemd/jsonl.lua` `flush_new_lines` 只写比游标新的样本）。原来只记在 `docs/history/CLAUDE-2.2.0.md`。
- **Tracking 的频段 / 小区 / SIM 色条会盖住没有数据的时段** 🟢 信号曲线在空档处断开，色条却直接连过去
  （`src/web/tabs/tracking.js` `busRuns`）。当时是有意留下的，没写明。

## 2. 真机核对 🔴

和 `docs/cellular-api-4.10.md` §6 末尾的清单一起做。除标明的以外都是只读。2026-12-25 在 4.10.0 真机（单卡、中国移动
5G SA）上做过一轮只读核对，下面是剩下的。

- **锁小区的"立即回滚"、"保留"和 60 秒到期自动回滚**（会写入，每次断网约 11 秒）：改频段的布防和"立即回滚"已在真机上走通
  （契约 §6 第 1 条），这三条还没有。
- **扫描一次小区**（断网约 5–10 分钟）：记下真实耗时，看会不会超过 300 秒。

- 状态栏"?"展开后的排版，电脑和手机各看一眼（3.0.3）。
- **NSA 下**（这台机器近 30 天只有 SA 和 LTE，要换到有 NSA 的网络）：Cell lock 卡片"5G 小区"和"LTE 锚点"两段的 PCI、频点，与 `AT+QENG="servingcell"` 是否一致。
- **两张 SIM**：先后以 SIM1、SIM2 为当前卡，在控制台跑 `AT+QSPN` 和 `AT+CIMI`，确认回的是当前那张卡。2.2.0 修的
  "SIM1/SIM2 分不清"一直没有真机确认。只插 SIM1 时是对的：`sub_id` 1 回的是 SIM1，`sub_id` 2 回 `+CME ERROR: 3`；还差
  插两张卡的情况。
- 4.10 自动切卡时，`current_sim_slot` 和实际走数据的卡会不会不同。4.8 上见过不同（`docs/knowledge.md` §4.3），4.10 的
  二进制看起来会一起切换，两种说法没有对上。
- 在控制台改频段后，GL 自己的页面会不会刷新状态（会写入）。
- **吞吐车道是否漏算 Wi-Fi 设备的流量**：手机连 Wi-Fi 下载大文件，把 Tracking 的吞吐和 GL 自己的流量统计对一下
  （`cellular.collect get_traffic {bus}` 的 `traffic_total`，累计字节数）。原因见 §4。
- 勾着"保留设置"**实际升级一次固件**，确认 Modem 页、守护进程和设置都还在（会写入）。

## 3. 没做的改进

除新功能外，都来自 2026-11-02 的一次界面审查。动手前先看一眼当前页面，确认问题还在。

- **控制台**：`/` 聚焦搜索、Ctrl+L 清屏（审计 §2.4 整节标了 ✅，这两个其实没做）；Ctrl+R 搜历史；方向键选指令库条目；
  复制解析后的表格。
- **无障碍**：频段按钮没有 `role` / `aria-checked` / 键盘焦点；标签栏没有 `tablist` / `aria-selected`；图表不能用键盘移动。
- **频段按钮**：选中时白字配薄荷绿，对比度约 2.1:1。
- **电池页**：充电状态色带没有图例；`chargeState` 没有死区，±2 mA 就会在两种状态间跳（建议 ±10 mA）；"Estimating…"
  没说在等什么。
- **小区扫描**：同一个物理小区的 AT&T 和 FirstNet 会列成两行。
- **每日用量图**（审计 §4.5 只做了吞吐车道）；README 的截图还是旧界面（审计 §7）。
- **Config 页的闪存备份说明**只写了"一天约 6 MiB"，没写峰值。每路数据保留 24–48 小时、分两个文件，按 2.x 的样本大小
  估算约 14–18 MB。
- **新功能，做不做待定**（审计 §4.9）：信号弱自动切卡、USSD、AT 库补条目。自动切卡可以先在 `mudi-emu up` 里给 GL 真正的
  failover 发 `SIGNAL_ERROR`，看它怎么反应再决定。
- **写入流程对着 GL 的真程序测一遍**：频段和锁小区的"确认或回滚"现在只对着脚本假造的 `glc` 测过；`test/gl-real.test.py`
  只覆盖采集器和 AMBR。目标是用 GL 自己的 `glc`、`cellular_manager` 加模组模型，把整条路径跑通。
- **两个仓库都没有 LICENSE，也没有 CI**，由维护者决定。

## 4. 要补进文档的内容

- **给 `CLAUDE.md`：维护者定的规矩**（2026-11-02）："如果分析了基带可以确定的行为，尽量不要写多余的兼容"。固件、基带或运行
  GL 能确定的行为就直接实现，不加自检或兜底层。
- **`docs/architecture.md` R4 那一行写错**：AMBR 来自 `cellular.sim status`，不是 `cellular.sim info`
  （`docs/cellular-api-4.10.md` §2 是对的）🟢。
- **吞吐车道的已知局限** 🟡：E5800 开着高通 IPA 硬件转发（`etc/data/ipa/IPACM_cfg.xml` 把 `rmnet_data*` 列为 WAN，设备树
  `hwnat = true`），Wi-Fi 设备的流量可能绕过 `/sys/class/net/<dev>/statistics`，曲线会偏低；路由器自己发起的流量（测速）
  不受影响。维护者的决定："不用，不影响使用即可"，所以没做备用方案。真要做，用 GL 的模组侧计数
  （`cellular.collect get_traffic`）。`src/lib/mudimodemd/speedtest.lua` 开头"包含其他设备的流量"那句也要相应放宽。
- **`quec_battery` 什么时候改充电电压** 🟡：只在温度跨档时写一次（二进制 0xbf3c 处，和上次相同就跳过），所以
  `docs/cellular-api-4.10.md` §6 🔴 第 2 条基本可以结掉。真机上想看：`touch /tmp/quec_battery_log` 后在 `logread` 里找
  `sgm41542 set full volt`。
  档位：≤0 °C 0 mA；3–15 °C 1325 mA；18–35 °C 5300 mA；38–42 °C 3710 mA（以上 4400 mV）；45–47 °C 2650 mA；
  50–57 °C 1325 mA；≥60 °C 0 mA（以上 4180 mV）；档与档之间保持原状态。
- **两张 SIM 共用一个网络接口** 🟢（真机：两个接口都在 `rmnet_data0` 上）：内置模组的接口固定叫 `modem_cpu`（v4）和 `modem_cpu_6`（v6），不分卡槽
  （`libcmutils.so` 0x8f70，`/etc/uci-defaults/network_gl_cellular`）。测速、吞吐和连通性探测"取第一个 rmnet 接口"的
  做法靠的就是这一点。`modem_1_1_s1_6`、`modem_2_1_s1_6` 在 4.10 上
  也还在，但协议是 `dhcpv6`、没有连上，不会被选中。
- **`modem_AT` 何时通知 GL 刷新状态** 🟡：请求里带 `source_flag = 1` 才通知（0xa494）。控制台带了；`mudimodem-revert` 和
  `src/lib/rpc/core.lua` 的 `at()` 没带。
- **GL 自带、我们还没用到的接口** 🟡（大多来自二进制字符串，用之前按 mudi-emu `re/NOTES.md` 的方法核对）：
  - `cellular.failover switch_event {event, slot, bus}`：事件有 `MANUAL_SWITCH`、`TIMED_SWITCH`、`DATA_EXHAUSTED`、
    `NETWORK_ERROR`、`DATA_RESET`、`SIGNAL_ERROR`。做自动切卡从这里入手。
  - `cellular.cm`：`cm_get_status`、`cm_get_dial_runtime_status`（拨号阶段和失败原因）；`cm_dial_restore` 会写入。
  - 短信：`modem.get_sms_list` / `send_sms` / `remove_sms` / `set_sms`，以及 `sms-forward.*`。
  - 选网：`scan_operator_list` 超时 600 秒；模式 `MANUAL` = 1、`MANUAL_AUTO` = 4。
  - 诊断：`modem.get_debug_msg`（`debug_at_info`，约 30 条只读 AT）、`get_nitz_info`（`AT+QLTS=2`，网络时间）；
    `/usr/bin/Cellular_debug.sh 1|0` 开关 GL 的蜂窝日志，写到 `/tmp/cellular_manager.log`。
  - 流量统计：配置在 `/etc/config/traffic.json`，清零由 `/etc/gl_crontabs/crontabs.d/traffic-<bus>-sim<N>` 定时执行。
- **4.10.2 beta6 粗看** 🟡：`e5800-4.10.2_beta6-1104-1028-1793172021.zip`，两个基带文件都变了，但北美版的版本号仍是
  `RG650VNA01ACR02A04G8G`。所以版本号相同不等于基带相同。安装器接受所有 ≥ 4.10 的固件，正式版出来后要重新核对。
- **发版步骤**：改 `version.json`、CHANGELOG 的标题和日期、`tools/preview.js` 里假的 `app_version`，开 PR，用合并提交并进
  `main`。路由器直接读 `main` 上的 `version.json`，合并即发布；不升版本号，已安装的设备收不到更新提示。
- **和上游的关系**：分叉点是 `e1e678d`，上游（kevinherzig/MudiModem）看到 1.8.0（`dcc5d6b`）为止。直接合并有 7 个文件冲突，
  还会带回已经删掉的 LCD 代码，所以只手工移植需要的修复。
- **`seg.bin`**（235 KB，GL 库的代码转储）还在 git 历史里（`c43aef6` 加入，`098b8db` 删除）。维护者决定不为它重写历史。

## 5. mudi-emu

模拟器的待办在它自己的仓库里：`tools/mudi-emu/docs/todo.md`。和 MudiModem 有关的主要是 `up --web`：在 GL 真正的后台里测
我们的页面。

## 6. 在 Windows 上开发

2026-12-24 查官方文档和仓库代码得出。2026-12-25 在 WSL 2（Ubuntu 24.04）里实际跑通了 Python、Lua 和 sh 测试；Node 测试和
页面预览还没在 WSL 里装。

- **要装的**：`lua5.1 lua-cjson busybox qemu-user-static binutils-aarch64-linux-gnu shellcheck`，再
  `mudi-emu fetch && mudi-emu extract`（下载约 370 MB，解包后共约 1 GB）。
- **三个会让测试误报失败的环境问题**：
  - WSL 的 `networkingMode = mirrored` 下 `curl --interface lo` 连不上，`test/speedtest-emu.test.py` 会报
    `latency probe failed`。放进独立网络空间跑：`unshare -n -m sh -c 'mount -t sysfs sysfs /sys && ip link set lo up; exec python3 …'`。
  - 新克隆没有 `build/` 目录，`test/gl-real.test.py` 会直接出错，先建一个。
  - Node 21 以上的 `navigator.language` 跟随系统语言：在中文 Windows 上直接跑 `test/*.test.js`，约 29 个会因为渲染成中文而失败。
- **要用 WSL 2。** 测试、`mudi-emu` 和部署脚本都依赖 Linux（qemu-user、挂载命名空间、overlayfs、`debugfs`、GNU tar）。
  先跑 `tools/mudi-emu/bin/mudi-emu check` 看缺什么；`mudi-emu up` 需要 root。
- **仓库放哪里**看代理在哪里运行：
  - 代理在 WSL 里（Claude 桌面版的 WSL 会话，或 Codex 在设置里切到 WSL）：放在 WSL 的家目录，不要放 `/mnt/c`。推荐这种。
  - 代理在 Windows 上，用 `wsl` 跑命令：放在 Windows 盘，WSL 里经 `/mnt/c/…` 访问。`MUDI_EMU_FIRMWARE` 指到 WSL 家目录下
    （固件里有大量链接和权限）；`npm` 只在 WSL 里跑（esbuild 分平台）。
- **Codex 默认不读 `CLAUDE.md`**：在它的 `config.toml` 里加 `project_doc_fallback_filenames = ["CLAUDE.md"]`，再让它复述一遍
  规矩，确认读到了，尤其是"未经要求不在真机上执行写入命令"。
- **连 Mudi**：把公钥追加到路由器的 `/etc/dropbear/authorized_keys`，在 `~/.ssh/config` 里取名 `mudi`；`tools/deploy.sh` 用的是
  `BatchMode=yes`，不能输密码。
- **电脑另留一条上网线路**：扫描小区、改频段会断开 Mudi 的蜂窝网络，只靠它上网的话，代理也会跟着断线。
