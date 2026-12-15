# Blacklight: Warfront Shader（《黑光进化》专属战区光影包）

> 面向 Minecraft 1.21.1（NeoForge + Iris）《黑光进化（Blacklight: Ascension）》的专用战区光影包，针对现代都市建筑、航母海港、夜间炮火与大规模尸潮场景定制渲染管线，完整兼容高空 RTS 俯视、无人机热成像、远景天际线与 Distant Horizons 超远视距，避免夜间泛光过曝、特效遮挡与远景抗锯齿闪烁。

---

## 一、光影简介与安装使用指南

### 1. 专属设计目标与适配特性
通用写实或奇幻光影在《黑光进化》的现代都市战场中容易出现四类渲染问题：
1. **夜间炮火与照明弹过曝失真**：黑光通过独立通道绘制远距探照灯、浓烟与爆炸，通用光影的高强度泛光（Bloom）会使夜战画面发白糊成一片。
2. **高空俯视指挥（RTS）起雾与闪屏**：常规光影按三维斜距计算雾效，拉高视角后城区会被灰雾淹没；远方密集尸潮在常规 TAA 下也容易出现频闪。
3. **重型载具接地感不足与海港远岸断层**：写实比例军车与坦克需要贴地接触阴影，南港航母及 Distant Horizons（DH）远景海面需要与原生区块统一雾色和水深过渡。
4. **缺少疫情红区氛围联动**：搭配本仓库提供的轻量可选组件（`Blacklight-Warfront-Red-Zone`），单人进入感染红区时，空气色调与菌落尘柱会随服务端真实疫情阶段平滑过渡。

**Warfront Shader** 针对上述场景独立编写，不依赖或包含第三方受限许可光影代码。

### 2. 安装与启用方式（无需修改主 Mod）

**运行环境要求**：
- Minecraft Java **`1.21.1`** + NeoForge **`21.1.244+`**（推荐 `21.1.268`）+ Java **`21`**
- 渲染前置：**Iris `1.8.14-beta.1+mc1.21.1`** + **Sodium `0.8.13+mc1.21.1`**（可选 Sodium Extra `0.9.4`）

**安装步骤**：
1. 从本仓库 `dist/`（或 Releases）下载 **`Blacklight-Warfront-Shader-R15-ClearDistance-WaterFix.zip`**，**不要解压**，直接放进游戏目录的 `shaderpacks/` 文件夹。
2. *(可选 · 仅单人世界)* 如果想在红区看到随疫情动态变化的红雾与菌落尘柱，把 `dist/Blacklight-Warfront-Red-Zone-1.0.3.jar` 放进 `mods/`（已适配 NeoForge `21.1.244+` 与《黑光进化》`1.1-test.11` 至 `1.2.0` / 8.0；多人联机或不装也能正常运行，光影会自动平滑回落到常规氛围）。
3. 进游戏打开 **选项 → 视频设置 → 光影包**，选中本光影即可。

### 3. 三档画质怎么选？

| 档位 | 适合场景 | 画面与性能取舍 |
| :--- | :--- | :--- |
| **Performance（流畅）** | 核显 / 笔记本 / 东墙万级尸潮大混战 | 1024 阴影 + 2D 云，关闭体积光与全局光照，优先保帧率 |
| **Balanced（均衡 · 默认推荐）** | 主流独立显卡日常游玩与录屏 | 2048 柔化阴影 + 彩色体素全局光照 + 体积云 + 水面波纹与焦散，画质与帧率最佳平衡 |
| **Cinematic（影视）** | 高配显卡截图 / 宣传片拍摄 | 3072 阴影 + 高采样体积云/体积雾 + 电影变形光晕 |

### 4. 配置建议与注意事项
- **按键冲突提醒（非常重要）**：Iris 默认按 **`O`** 打开光影菜单，而《黑光进化》里 **`O`** 是打开军方 3D RTS 俯视指挥。建议在 **选项 → 按键绑定** 里把 Iris 的光影菜单改到别的键（例如 `K` 或小键盘键）。
- **搭配 Distant Horizons（DH `3.3.3`）看超远景时**：在 `config/DistantHorizons.toml` 中建议将 `numberOfThreads` 设为 `2`（单线程下南港大面积远景容易排队不出块），`overdrawPrevention` 设为 `"0.6"`。
- **水波与玻璃开关**：在 Iris 光影设置 →「水面与反射」里可以独立开关水波（`WATER_WAVES`），关闭后水波法线与浅水焦散会完整停用，玻璃保持干净透亮。

---

## 二、渲染管线与技术规格（Technical Specification）

> **架构速览（Technical Summary）**：本仓库为独立外部光影与可选客户端桥接仓库，**零修改《黑光进化》主 Mod 源码、存档或配置**。现行最新实测版本为 **`R15-ClearDistance-WaterFix`**（`84` 个 `shaders/` 文件，在 `v4.3.0` 基础上完整合入 Distant Horizons `dh_terrain`/`dh_water` 管线、红区 `district_atmosphere`/`colony_dust` 联动、24% 晴天远雾收敛以及 `WaterFix` 水面/玻璃/DH 视线水厚修订）。

### 1. 仓库结构与职责边界

```text
blacklight-warfront-shader/
├── shaders/                        # 84 个 GLSL 着色器与配置文件（最新 R15-ClearDistance-WaterFix 源码）
│   ├── shaders.properties          # Iris 1.8.14+ 管线、colortex0..11 缩放与混合、3D Image、三档预设与双语菜单
│   ├── block.properties / entity.properties / item.properties
│   ├── gbuffers_*.{vsh,fsh}        # 主几何通道（含 beaconbeam 战场特效保护、water 水面/玻璃修正）
│   ├── dh_terrain.{vsh,fsh}        # Distant Horizons 远景地形着色器
│   ├── dh_water.{vsh,fsh}          # Distant Horizons 远景水体着色器（沿视线距离水厚）
│   ├── shadow.{vsh,fsh} / shadowcomp*.csh  # 阴影与 3D 彩色体素洪泛 GI（Compute Shader）
│   ├── composite*.{vsh,fsh} / final.{vsh,fsh}  # 体积雾、体积云、TAA、分时 Bloom、局部钳制锐化与色调映射
│   ├── lib/                        # 核心公用库（sky / lighting / dh_surface / district_atmosphere / colony_dust / city_ground_border / settings）
│   └── lang/{en_us,zh_cn}.lang     # Iris 光影选项中英双语本地化
├── compat/red-zone/                # 可选客户端桥接 Mod 源码（Blacklight-Warfront-Red-Zone 1.0.3，纯 Java 21 + 2 组单测）
├── tools/
│   ├── audit_shaders.py            # 静态 GLSL / 属性 / 契约审计脚本
│   └── package_shaderpack.py       # 确定性可复现 ZIP 打包器（固定时间戳 + SHA-256 sidecar）
└── dist/
    ├── Blacklight-Warfront-Shader-R15-ClearDistance-WaterFix.zip  # 可直接装入 shaderpacks/ 的最新成品包
    ├── Blacklight-Warfront-Red-Zone-1.0.3.jar                     # 可选红区桥接成品 JAR（兼容黑光 8.0 / NeoForge 21.1.268）
    └── SHA256SUMS.txt              # 校验指纹清单
```

### 2. 核心渲染管线与《黑光进化》契约（Invariants）

| 机制 / 契约点 | 负责文件 | 关键技术实现与必须守住的不变量 |
| :--- | :--- | :--- |
| **Iris 扩展特性** | `shaders/shaders.properties` | 声明 `iris.features.optional=COMPUTE_SHADERS CUSTOM_IMAGES`；使用 4 张自定义 3D Image：`cloudNoise3DTex` (`64^3 RGBA8`)、`voxelDataTex` (`64×48×64 R32UI`)、`lightVolATex`/`lightVolBTex` (`64×48×64 RGBA16F` 乒乓体素光照)。 |
| **主 Mod `AFTER_ENTITIES` 战场特效契约** | `shaders/shaders.properties`<br>`shaders/gbuffers_beaconbeam.*` | `alphaTest.gbuffers_beaconbeam=off`、`beaconBeamDepth=false`；主 Mod 的 `BattlefieldSkylineRenderer` 通过 `beacon_beam` 渲染低透明度探照灯/烟柱/爆炸，预乘辐射与覆盖率累计至 `colortex11`，后续透明表面按透射率衰减、不透明几何清空该层，杜绝泛光过曝与吞特效。 |
| **G-Buffer 与半分辨率缓冲分配** | `shaders/shaders.properties` | `colortex1`（法线与材质粗糙度标签）在水体/粒子通道禁混合（`blend.*.colortex1=off`）；`colortex2/3/4/5/7/10` 走 `0.5×0.5` 半分辨率（Bloom/体积雾/时序 SSGI），`colortex9`（时序 3D 体积云）走 `0.75×0.75`。 |
| **高空 RTS 防灰与 TAA 防闪** | `shaders/lib/sky.glsl`<br>`shaders/composite*.fsh`<br>`shaders/final.fsh` | 距离雾基于水平距离计算避免俯视起灰；晴天原生与 DH 共用远雾混合上限收敛至 `24%`；TAA 对高对比细边降低历史权重，远处暗部尸潮独立历史策略、手部零历史；锐化限制在局部颜色邻域内防振铃。 |
| **Distant Horizons 衔接与 `WaterFix` 修订** | `shaders/dh_terrain.*`<br>`shaders/dh_water.*`<br>`shaders/gbuffers_water.fsh`<br>`shaders/lib/dh_surface.glsl`<br>`shaders/lib/city_ground_border.glsl` | `dhShadow.enabled=false`，原生与 DH 共用福田/LA 城市边界地坪高度对齐（`city_ground_border.glsl`）；`WaterFix` 修正低视距水面边界、浅蓝玻璃透明度、泡沫深度判定、`WATER_WAVES` 开关完整生效，以及 DH 水体改用**沿视线路径长度**计算水厚消除远岸硬边。 |
| **单人战役红区动态大气桥接** | `compat/red-zone/`<br>`shaders/lib/district_atmosphere.glsl`<br>`shaders/lib/colony_dust.glsl` | 可选客户端 Mixin 组件（`io.warfront.redzone`）在单人内置服务器安全采样 21×21 列 `CityEcology.zone` 及 256 格内最近 4 处菌落/红孢子源，通过 Iris Uniform 传入着色器（见下表）。进入多人服、切换维度、开启特殊视觉或样本过期时自动清零回落，不写入任何存档。 |

#### 红区桥接 Uniform 契约（`CRISIS_FOG_SYNC`）

| Uniform | 类型 | 语义与安全约束 |
| :--- | :--- | :--- |
| `blEcoValid` | `int` | `1` = 当前主相机列存在权威有效样本；安全回落/非单人/过期时为 `0` |
| `blEcoZone` | `int` | 生态区编号：`0` 绿区、`1` 黄区、`2` 红区（必须配合 `blEcoValid == 1` 读取） |
| `blEcoStage` | `int` | 服务端全局疫情阶段 `WorldOutbreakSystem.stage` |
| `blRedWeight` | `float` | `(0, 1]` 红区内侧 6 格渐入权重；绿/黄/未知列恒为 `0.0` |
| `blViewMode` | `int` | `0` 普通、`1` 军事 RTS、`2` 飞行投射、`3` 军事无人机、`4` 导演镜头 |
| `blRedSpot0..3` | `vec4` | `xyz` 为相对真实主相机的世界轴偏移，`w` 为表现半径（方块） |
| `blSpotStrength` | `vec4` | 对应 4 处源的 `[0, 1]` 视觉强度，未用槽位为 `0.0` |

### 3. 本地校验与可复现打包命令

```bash
# 1. 静态审计全部 84 个着色器、Uniform 与管线属性契约
python tools/audit_shaders.py

# 2. 从 shaders/ 重新打一份确定性可复现光影 ZIP（输出到 dist/ 并生成 .sha256）
python tools/package_shaderpack.py --source-dir shaders --name Blacklight-Warfront-Shader-R15-ClearDistance-WaterFix.zip --force
```

### 4. 验证范围与已知边界
- **已验证**：
  - 静态审计与 ZIP 完整性校验通过；`Blacklight-Warfront-Red-Zone-1.0.3.jar` 已针对最新封板《黑光进化 8.0》（`1.2.0.swarm.35`）+ NeoForge `21.1.268` + Iris `1.8.14-beta.1` 完成 Java 21 编译、`ZoneGridTest` / `IrisContractTest` 全绿及零 JPMS 分裂包校验；
  - 实机验证记录（Minecraft `1.21.1` / NeoForge `21.1.244` & `21.1.268` / Iris `1.8.14-beta.1` / Sodium `0.8.13` / 官方 DH `3.3.3` / `2560×1600@60`）：全部 GLSL 程序链接零报错、零 `GL Error`；实测覆盖福田哨卡/南营、夜间要塞照明弹、南港海岸（RD16→RD24 & DH 2 线程 6/6 命中）、`WaterFix` 水波开关/玻璃/远岸水厚误差 ≤ 0.53 格，以及黑光 8.0 东墙 24k 尸潮联调（Balanced 档零报错稳定运行）。
- **明确未覆盖 / 边界**：
  - `Blacklight-Warfront-Red-Zone` 仅面向**单人内置服务器**设计，多人联机自动安全退回常规光影；
  - 未针对 OptiFine 或非 Iris 1.8.14+ 管线做兼容测试；
  - 超远视距在 DH 覆盖带极外缘（约 `X=-15` / `Z=2063`）仍存在天然体素加载外缘边界；
  - 其余 GPU 型号（AMD / Intel Arc）与第三方大型光影生态整合包尚待更广泛玩家实机反馈。

---

## 三、许可与归属

- 本仓库 GLSL 着色器、打包/审计工具及 `compat/red-zone` 桥接源码均采用 **GPL-3.0-only** 许可，与《黑光进化（Blacklight: Ascension）》主项目保持一致，见 [LICENSE](LICENSE)。
- 全部着色器与桥接代码为项目原创实现，不包含任何第三方闭源光影代码或商业版权素材。
