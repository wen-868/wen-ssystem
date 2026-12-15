<template>
  <!--
    商品库 主界面（设计稿 v1.6 #sec-goods 第 1 个 figure，行 2241~2449）
    根节点为内容片段，不写 .pf-main（由 PlatformLayout 包裹）。
    结构：页头 → 5 张 KPI → 5 子 Tab（①②③④⑤）→ 租户调取机制面板 → 跨版块联动说明。
    ② 类目管理 / ③ 品牌库 子 Tab 由 <LibraryBrands> 片段渲染（对应「编辑类目」等子 Tab）。
    数据（③-b #4 整改：按主行逐条分行，不再整段写"暂无对应接口"）：
          · SPU 列表 / 品牌列表：listSpusApi / listBrandsApi（已有）
          · 商品详情 + SKU 明细：getSpuApi（① #10/#14，**接口已有，本卡接线**）
          · 审核队列：listSpusApi({status:'PENDING'}) + PUT /spus/:id/status（① #20，**接口已有，本卡接线**）
          · 上下架：PUT /spus/:id/status {status:'OFFLINE'|'APPROVED'}（S3-111 ②，S3-110 已放开 APPROVED↔OFFLINE）
          · KPI「类目数」+ ② 类目子 Tab：GET /platform/library/categories（S3-111 ①，租户类目只读聚合）
          · KPI「本月租户调取」+ ④ 调取统计（排行 / 趋势）：GET /platform/library/stats | stats/rank | stats/trend
            （C6-4-1 后端已就绪，C6-5 前端接线）→ 无数据走诚实空态；请求失败走**错误态**（不静默成 0 / 空态）
          · 审核流水（详情弹窗）：GET /platform/library/spus/:id/review-logs（C6-2-T5，C6-5 接线）
          · 按类目分布：本期不提供（R1 裁定：公共类目树不存在、t_library_spu 无类目列）→ 只给说明，不画假图
          · 「商品总量 / 品牌数 / 待审核」三个 KPI：后端无汇总端点 ⇒ 保持 —（登记立项，不用假数充数）
    存量缺陷（原第 1066 行 TypeError：drinkBrandDb[i % drinkBrandDb.length.specs.length]）
          随整文件重写已彻底移除全部假数据生成逻辑，不再存在该缺陷。
  -->
  <div class="goods-page">
    <!-- ════════ 页头 ════════ -->
    <div class="pg-hd">
      <div>
        <div class="pt4">商品库</div>
        <p class="pd">
          平台公共主数据 · 租户侧只读检索 + 复制式调取 · 数据口径：调取次数为当月 1 日至今累计 · 更新于 2026-09-11 09:30
        </p>
      </div>
      <div class="pg-act">
        <span class="btn" @click="todo('导出主数据（待立项：并入 T2 导出中心 / CSV 直出）')">
          <svg width="13" height="13" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" aria-hidden="true"><path d="M21 15v4a2 2 0 01-2 2H5a2 2 0 01-2-2v-4M7 10l5 5 5-5M12 15V3"/></svg>
          导出主数据
        </span>
        <span class="btn" @click="goImport">批量导入 Excel</span>
        <span class="btn btn-p" @click="openSpuModal()">+ 录入商品</span>
      </div>
    </div>

    <!-- ════════ KPI ════════ -->
    <!-- ①「类目数」接 GET /platform/library/categories（S3-111 ①，真值口径见 kd 说明）；
         ②「本月租户调取」接 GET /platform/library/stats（C6-5：失败 ⇒ 错误态，无数据 ⇒ 暂无数据，均不冒充 0）；
         ③「商品总量 / 品牌数 / 待审核」后端无汇总端点 ⇒ 保持诚实空态 —，不用假数充数 -->
    <div class="g5">
      <div class="kpi">
        <div class="kt">商品总量</div>
        <div class="kv">—</div>
        <div class="kd">已发布 · 审核中 · 已下架</div>
      </div>
      <div class="kpi">
        <div class="kt">类目数</div>
        <div class="kv">{{ categoryLoading ? '…' : categoryTotal }}</div>
        <div class="kd">租户 × 类目聚合行数（接口返回数组长度）</div>
      </div>
      <div class="kpi">
        <div class="kt">品牌数</div>
        <div class="kv">—</div>
        <div class="kd">已授权 · 待授权</div>
      </div>
      <div class="kpi">
        <div class="kt">本月租户调取</div>
        <div class="kv" :style="statsError ? { color: 'var(--color-danger)' } : undefined">{{ kpiMonthCallText }}</div>
        <div class="kd">{{ statsError ? '请求失败（错误态，非"无数据"）' : '当月 1 日至今 · 数据源：调取流水' }}</div>
      </div>
      <div class="kpi">
        <div class="kt">待审核商品</div>
        <div class="kv">—</div>
        <div class="kd">AI 采集 · 供应商提交</div>
      </div>
    </div>

    <!-- ════════ 子 Tab 切换 ════════ -->
    <div class="panel mt12">
      <div class="tabs">
        <span class="tab" :class="{ on: activeTab === 'spu' }" @click="activeTab = 'spu'">① 商品主数据</span>
        <span class="tab" :class="{ on: activeTab === 'category' }" @click="activeTab = 'category'">② 类目管理</span>
        <span class="tab" :class="{ on: activeTab === 'brand' }" @click="activeTab = 'brand'">③ 品牌库</span>
        <span class="tab" :class="{ on: activeTab === 'stats' }" @click="activeTab = 'stats'">④ 调取统计</span>
        <span class="tab" :class="{ on: activeTab === 'review' }" @click="activeTab = 'review'">⑤ 审核队列 <span class="v16-tag lt">v1.6</span></span>
      </div>

      <div class="p-bd">
        <!-- ───────── ① 商品主数据 ───────── -->
        <div v-show="activeTab === 'spu'">
          <div class="panel">
            <div class="p-hd" style="border-bottom:none;padding-bottom:4px">
              <span class="pt"><span class="tag tag-b" style="margin-right:6px">Tab 1</span>商品主数据</span>
              <span class="ph-s">平台运营录入 / AI 采集 / 供应商提交三源归一 · 标准条码 GS1 优先，无 GS1 用平台编码（P-年份-流水）</span>
            </div>
            <div class="p-bd">
              <!-- 筛选器：品牌 / 状态 / 关键词为真实筛选参数；「类目路径」「数据来源」本期不支持
                   （后端 /spus 无对应筛选参数）⇒ 保留结构并显式标注，不复述能力缺失类措辞 -->
              <div class="frow" style="margin-bottom:10px">
                <span class="fld" style="flex:1">
                  <span>类目路径</span>
                  <span class="sel" title="本期不支持（后端 /spus 无类目筛选参数）">全部类目 ▾</span>
                </span>
                <span class="fld" style="width:var(--rbac-perm-col-w)">
                  <span>品牌</span>
                  <select class="fsel" v-model="spuFilter.brandId" @change="searchSpus">
                    <option :value="undefined">全部品牌</option>
                    <option v-for="b in brandOptions" :key="b.id" :value="b.id">{{ b.name }}</option>
                  </select>
                </span>
                <span class="fld" style="width:130px">
                  <span>状态</span>
                  <select class="fsel" v-model="spuFilter.status" @change="searchSpus">
                    <option :value="undefined">全部状态</option>
                    <option value="APPROVED">已发布</option>
                    <option value="PENDING">审核中</option>
                    <option value="OFFLINE">已下架</option>
                  </select>
                </span>
                <span class="fld" style="width:160px">
                  <span>数据来源</span>
                  <span class="sel" title="本期不支持（后端 /spus 无数据来源筛选参数）">全部来源 ▾</span>
                </span>
                <input class="ipt" style="width:210px" placeholder="搜索条码 / 商品名称 / 别名" v-model="spuFilter.keyword" @keyup.enter="searchSpus" />
                <span class="btn" @click="searchSpus">重置</span>
              </div>
              <div class="muted" style="font-size:var(--text-xs);margin:-2px 0 8px">
                注：「类目路径」「数据来源」两项筛选本期不支持（后端 /spus 无对应筛选参数，不参与查询）
              </div>

              <div class="tblwrap">
                <table class="tbl">
                  <thead>
                    <tr>
                      <th>标准条码</th>
                      <th>主图</th>
                      <th>商品名称</th>
                      <th>类目路径</th>
                      <th>产地</th>
                      <th>品牌</th>
                      <th>规格 / SKU</th>
                      <th>单位</th>
                      <th class="num">参考进价</th>
                      <th class="num">参考售价</th>
                      <th>状态</th>
                      <th>数据来源</th>
                      <th class="num">调取热度</th>
                      <th>操作</th>
                    </tr>
                  </thead>
                  <tbody>
                    <tr v-for="s in spuList" :key="s.id">
                      <td>{{ s.primaryBarcode || s.spuCode || '—' }}</td>
                      <td>
                        <span v-if="s.mainImage" class="v16-thumb" style="width:24px;height:24px">
                          <img :src="s.mainImage" style="width:100%;height:100%;border-radius:var(--radius-sm);object-fit:cover" alt="" />
                        </span>
                        <span v-else class="v16-thumb">图</span>
                      </td>
                      <td><b>{{ s.name }}</b></td>
                      <td>{{ s.categoryPath || s.categoryName || '—' }}</td>
                      <td>{{ s.origin || '—' }}</td>
                      <td>{{ s.brandName || '—' }}</td>
                      <td>{{ s.specs || '—' }}<span class="sub" v-if="s.skuCount">{{ s.skuCount }} 个 SKU</span></td>
                      <td>{{ s.unit || '—' }}</td>
                      <td class="num muted">—</td>
                      <td class="num muted">—</td>
                      <td><span class="tag" :class="spuStatusTag(s.status)">{{ spuStatusLabel(s.status) }}</span></td>
                      <td><span class="v11-src" :class="spuSourceClass(s.source)">{{ spuSourceLabel(s.source) }}</span></td>
                      <td class="num"><b>{{ s.hitCount ?? '—' }}</b></td>
                      <td>
                        <span class="btn-t" @click="openDetail(s)">查看</span>
                        <template v-if="s.status === 'PENDING'">
                          <span class="btn-t" @click="todo('转审核')">转审核</span>
                        </template>
                        <template v-else-if="s.status === 'OFFLINE'">
                          <span class="btn-t" @click="relistSpu(s)">重新上架</span>
                          <span class="btn-t dgr" @click="removeSpu(s)">删除</span>
                        </template>
                        <template v-else>
                          <span class="btn-t" @click="openSpuModal(s)">编辑</span>
                          <!-- S3-111 ②：下架仅对 APPROVED 展示（PENDING/REJECTED → OFFLINE 后端 400，不给"必崩"入口） -->
                          <span v-if="s.status === 'APPROVED'" class="btn-t" @click="offlineSpu(s)">下架</span>
                          <span class="btn-t dgr" @click="removeSpu(s)">删除</span>
                        </template>
                      </td>
                    </tr>
                  </tbody>
                </table>
              </div>
              <div v-if="spuList.length === 0" class="empty">暂无商品数据</div>

              <div class="pagebar">
                <span>共 {{ spuTotal }} 条 · 每页 {{ spuPageSize }} 条</span>
                <div class="pgbtns">
                  <span :class="{ on: spuPage === 1 }" @click="spuPage = 1; fetchSpus()">1</span>
                  <span v-if="spuTotalPages > 1" @click="spuPage++; fetchSpus()">›</span>
                </div>
              </div>

              <div class="tipbar mt8" style="padding:8px 11px">
                <span class="ic">i</span>
                <span><b>批量导入 Excel</b>：模板与「版块09 模板中心 · 商品导出模板」同源；导入触发三重查重（GS1 条码 / 平台编码 / 名称+规格），重复行可选择<b>跳过 / 覆盖参考价</b>；导入结果异步通知，失败行可下载错误明细。删除为<b>软删除</b>，已下架且无租户调取记录才可物理删除。</span>
              </div>
            </div>
          </div>
        </div>

        <!-- ───────── ② 类目管理 ───────── -->
        <div v-show="activeTab === 'category'">
          <!-- 注入同一份聚合结果：KPI「类目数」与列表展示同源同口径（S3-111 ①） -->
          <LibraryBrands section="category" :category-rows="categoryRows" :category-loading="categoryLoading" />
        </div>

        <!-- ───────── ③ 品牌库 ───────── -->
        <div v-show="activeTab === 'brand'">
          <LibraryBrands section="brand" />
        </div>

        <!-- ───────── ④ 调取统计 ───────── -->
        <div v-show="activeTab === 'stats'">
          <div class="p-hd" style="border-bottom:none;padding-bottom:4px">
            <span class="pt"><span class="tag tag-b" style="margin-right:6px">Tab 4</span>调取统计</span>
            <span class="ph-s">数据源：调取流水（当月 1 日至今）· 无数据不补 0 · 请求失败显示错误态</span>
          </div>

          <div class="g2" style="align-items:start">
            <!-- Top10 排行 -->
            <div class="panel" style="box-shadow:none">
              <div class="p-hd">
                <span class="pt">租户调取排行 Top10（本月）</span>
                <span class="ph-s">{{ rankSummaryText }}</span>
              </div>
              <div class="p-bd">
                <!-- 失败 ⇒ 错误态；无数据 ⇒ 空态；两种呈现必须可区分（不得把失败静默成空） -->
                <div v-if="rankState === 'error'" class="empty" style="color:var(--color-danger)">数据加载失败：{{ rankError }}</div>
                <div v-else-if="rankState === 'loading'" class="empty">加载中…</div>
                <template v-else>
                  <div class="tblwrap">
                    <table class="tbl">
                      <thead>
                        <tr>
                          <th style="width:44px">排名</th>
                          <th>租户</th>
                          <th class="num">本月调取</th>
                          <th>常用类目</th>
                        </tr>
                      </thead>
                      <tbody>
                        <tr v-for="t in tenantRank" :key="t.tenantId || t.rank">
                          <td><span class="tag" :class="t.rank <= 5 ? 'tag-b' : 'tag-gy'">{{ t.rank }}</span></td>
                          <td><b>{{ t.tenantName }}</b></td>
                          <td class="num"><b>{{ t.callCount }}</b></td>
                          <!-- 常用类目无数据源（按类目分布本卡 R1 裁定本期不实现）⇒ 显式 —，不编类目 -->
                          <td class="muted">—</td>
                        </tr>
                      </tbody>
                    </table>
                  </div>
                  <div v-if="rankState === 'empty'" class="empty">暂无调取排行数据</div>
                </template>
              </div>
            </div>

            <!-- 近 30 天趋势 -->
            <div class="panel" style="box-shadow:none">
              <div class="p-hd">
                <span class="pt">近 30 天调取趋势</span>
                <span class="lg-row"><span><i style="background:var(--chart-1)"></i>日调取次数</span></span>
              </div>
              <div class="p-bd">
                <div class="chart-box">
                  <!-- 接 GET /platform/library/stats/trend（C6-5）→ { days, items: [{date,count}] }；失败走错误态 -->
                  <div v-if="trendState === 'error'" class="empty" style="color:var(--color-danger)">数据加载失败：{{ trendError }}</div>
                  <div v-else-if="trendState === 'empty'" class="empty">暂无调取趋势数据</div>
                  <div v-else-if="trendState === 'loading'" class="empty">加载中…</div>
                  <svg v-else class="chart" viewBox="0 0 640 170" role="img" aria-label="近30天租户调取趋势折线图">
                    <g stroke="var(--chart-grid)" stroke-width="1">
                      <line x1="40" y1="18" x2="620" y2="18" />
                      <line x1="40" y1="55" x2="620" y2="55" />
                      <line x1="40" y1="92" x2="620" y2="92" />
                      <line x1="40" y1="129" x2="620" y2="129" />
                    </g>
                    <polyline fill="none" stroke="var(--chart-1)" stroke-width="2.5" stroke-linejoin="round" stroke-linecap="round" :points="trendPoints" />
                  </svg>
                </div>
                <div class="tipbar mt8" style="padding:8px 11px">
                  <span class="ic">i</span>
                  <span>口径：按日聚合<b>调取流水</b>（COPY 调取计入；扫码反查 / 接口查询不计入）；<b>无调取的日期不补 0</b>，折线只连真实有数据的点。</span>
                </div>
              </div>
            </div>
          </div>

          <!-- 按类目分布：R1 裁定本期不实现（公共类目树不存在、t_library_spu 无类目列）⇒ 只给「本期不提供」说明 -->
          <div class="panel mt12" style="box-shadow:none">
            <div class="p-hd">
              <span class="pt">按类目分布</span>
              <span class="ph-s">本期不提供</span>
            </div>
            <div class="p-bd">
              <div class="empty">{{ categoryDistNote }}</div>
            </div>
          </div>
        </div>

        <!-- ───────── ⑤ 审核队列 ───────── -->
        <div v-show="activeTab === 'review'">
          <div class="panel">
            <div class="p-hd" style="border-bottom:none;padding-bottom:4px">
              <span class="pt"><span class="tag tag-b" style="margin-right:6px">Tab 5</span>审核队列 <span class="v16-tag lt">v1.6</span></span>
              <span class="ph-s">AI 采集 + 供应商提交统一入队 · 通过即发布至租户检索侧</span>
            </div>
            <div class="p-bd">
              <div class="frow" style="margin-bottom:10px">
                <span class="fld" style="width:160px">
                  <span>来源</span>
                  <span class="sel">全部 ▾</span>
                </span>
                <span class="fld" style="width:170px">
                  <span>类目</span>
                  <span class="sel">全部类目 ▾</span>
                </span>
                <span class="fld" style="width:150px">
                  <span>提交时间</span>
                  <span class="sel">近 7 天 ▾</span>
                </span>
                <!-- 批量通过：走真实 PENDING 队列（① #20）；"置信度 ≥90% 快审"需 ai_confidence 列（C3 加列，未落地）⇒ 当前按"当前页全部待审"执行 -->
                <span class="btn" @click="batchApproveReview">批量通过（当前页待审）</span>
                <span class="btn" style="margin-left:auto" @click="todo('导出待审清单（待立项：并入 T2 导出中心）')">导出待审清单</span>
              </div>

              <div class="tblwrap">
                <table class="tbl">
                  <thead>
                    <tr>
                      <th>提交时间</th>
                      <th>商品名称</th>
                      <th>标准条码</th>
                      <th>类目</th>
                      <th>来源</th>
                      <th class="num">AI 置信度</th>
                      <th>提交方</th>
                      <th>操作</th>
                    </tr>
                  </thead>
                  <tbody>
                    <tr v-for="r in reviewList" :key="r.id">
                      <td>{{ r.submitTime }}</td>
                      <td><b>{{ r.name }}</b></td>
                      <td>{{ r.barcode }}</td>
                      <td>{{ r.category }}</td>
                      <td><span class="v11-src cus">{{ r.source }}</span></td>
                      <td class="num">{{ r.confidence ?? '—' }}</td>
                      <td>{{ r.submitter }}</td>
                      <td>
                        <span class="btn-t" @click="openDetail(r.raw)">查看</span>
                        <span class="btn-t" style="color:var(--color-success-text);font-weight:600" @click="approveReview(r)">通过</span><!-- S3-137-F1：文字用成功色文字变体 -->
                        <span class="btn-t dgr" @click="rejectReview(r)">驳回</span>
                      </td>
                    </tr>
                  </tbody>
                </table>
              </div>
              <div v-if="reviewList.length === 0" class="empty">暂无待审核商品</div>

              <div class="pagebar">
                <span>共 {{ reviewTotal }} 条 · 每页 {{ reviewPageSize }} 条 · 数据源：商品库 status=PENDING</span>
                <div class="pgbtns">
                  <span :class="{ on: reviewPage === 1 }" @click="goReviewPage(reviewPage - 1)">‹</span>
                  <span class="on">{{ reviewPage }}</span>
                  <span v-if="reviewTotalPages > reviewPage" @click="goReviewPage(reviewPage + 1)">›</span>
                </div>
              </div>

              <div class="tipbar mt8" style="padding:8px 11px">
                <span class="ic">i</span>
                <span>审核规则：<b>AI 置信度 ≥90%</b> 可批量快审，&lt;90% 逐条人工核验；供应商提交先过<b>入驻资质校验</b>；驳回必填模板化原因（条码无法核验 / 图片不合规 / 类目挂载错误 / 与现有商品重复），驳回记录留痕并回传提交方。AI 采集 / 清洗任务消耗大模型用量，计入「版块05 AI 中心」计量链路 <span class="v16-tag lt">联动版块05</span></span>
              </div>
            </div>
          </div>
        </div>
      </div>
    </div>

    <!-- ════════ 租户调取机制（全局策略） ════════ -->
    <div class="panel mt12">
      <div class="p-hd">
        <span class="pt">租户调取机制（全局策略） <span class="v16-tag lt">v1.6</span></span>
        <span class="ph-s">修改需超级管理员二次确认 · 配置变更全程留痕</span>
      </div>
      <div class="p-bd" style="display:grid;grid-template-columns:1fr 1fr;gap:var(--space-3);align-items:start">
        <div class="strat-card">
          <div class="strat-hd"><span class="tg"></span>允许租户调取<span class="tag tag-g">已开启</span></div>
          <p class="small mt6" style="color:var(--g5)">调取方式：租户在<b>商家后台检索公共库</b> → 选定商品 → 一键生成租户私有商品档案。<b>复制式调取</b>：生成后档案归租户所有，类目 / 品牌 / 条码带入，参考价仅作默认值，租户可自行修改进销价与库存策略。</p>
        </div>
        <div class="strat-card">
          <div class="strat-hd"><span class="tg"></span>更新不强制覆盖<span class="tag tag-g">已开启</span><span class="tg off"></span>强制覆盖<span class="tag tag-gy">已关闭</span></div>
          <p class="small mt6" style="color:var(--g5)">平台商品主数据更新（图片 / 属性 / 参考价）时<b>不强制覆盖租户已调取档案</b>；仅在租户侧商品列表提示<b>「平台有新版本可同步」</b>，由租户自行决定是否同步（可逐字段勾选）。</p>
        </div>
        <div class="strat-card">
          <div class="strat-hd"><span class="tg"></span>在线检索计入 API 额度<span class="tag tag-g">已开启</span></div>
          <p class="small mt6" style="color:var(--g5)">租户通过<b>接口在线检索公共库</b>（含小程序端扫码反查）计入套餐 <b>API 调用额度</b>，超限走增值扣费（与版块04 / 版块10 联动）；<b>调取生成档案动作本身不计费</b>；页面端人工检索不计额度。</p>
        </div>
        <div class="strat-card">
          <div class="strat-hd">发布角色与下架策略</div>
          <p class="small mt6" style="color:var(--g5)"><b>可发布</b>：平台运营（直接发布）· 供应商提交（资质校验 + 审核）· AI 采集（审核后发布）。<b>下架策略</b>：违规 / 侵权商品强制下架并通知已调取租户；存量租户档案保留，仅停止新增调取。<b>批量导入</b>：Excel 模板与版块09 模板中心同源，导入走三重查重。</p>
        </div>
      </div>
    </div>

    <!-- ════════ 跨版块联动说明 ════════ -->
    <div class="tipbar mt12">
      <span class="ic">i</span>
      <span><b>跨版块联动：</b>① <b>开放平台</b>提供商品数据查询 API（<code style="font-family:inherit;background:var(--g1);padding:1px 5px;border-radius:var(--radius-xs)">GET /v1/goods/search</code>、<code style="font-family:inherit;background:var(--g1);padding:1px 5px;border-radius:var(--radius-xs)">GET /v1/goods/{barcode}</code>），密钥签发与轮换见<b>版块14 开放平台</b>，调用计入租户 API 额度 <span class="v16-tag lt">联动版块14</span>；② AI 采集 / 清洗商品数据消耗<b>大模型用量</b>，走<b>版块05 AI 中心</b>计量与积分抵扣链路，成本由平台侧承担 <span class="v16-tag lt">联动版块05</span>；③ 边界说明：租户<b>自有</b>商品 / 客户 / 供应商档案在商家后台维护，总后台商品库仅承载<b>平台公共主数据</b>，不含任何租户私有数据。</span>
    </div>

    <!-- ════════ 录入/编辑商品弹窗（内容包一层 zx-scope） ════════ -->
    <div v-if="spuModal" class="ov" @click.self="spuModal = false"></div>
    <div v-if="spuModal" class="modal">
      <div class="m-hd">
        <span class="pt">{{ editingSpuId ? '编辑商品' : '录入商品' }}</span>
        <span class="d-x" @click="spuModal = false">✕</span>
      </div>
      <div class="m-bd">
        <div class="zx-scope">
          <div class="frow">
            <span class="fld" style="flex:1">
              <span>商品名称 <i style="color:var(--color-danger);font-style:normal">*</i></span>
              <input class="ipt" placeholder="如：农夫山泉饮用天然水 550ml×24" v-model="spuForm.name" />
            </span>
            <span class="fld" style="width:var(--rbac-perm-col-w)">
              <span>标准条码</span>
              <input class="ipt" placeholder="GS1 或 P-年份-流水" v-model="spuForm.spuCode" />
            </span>
          </div>
          <div class="frow">
            <span class="fld" style="flex:1">
              <span>类目路径</span>
              <input class="ipt" placeholder="如：白酒 / 酱香型" v-model="spuForm.categoryName" />
            </span>
            <span class="fld" style="width:var(--rbac-perm-col-w)">
              <span>品牌</span>
              <select class="fsel" v-model="spuForm.brandId">
                <option :value="null">无品牌</option>
                <option v-for="b in brandOptions" :key="b.id" :value="b.id">{{ b.name }}</option>
              </select>
            </span>
          </div>
          <div class="frow">
            <span class="fld" style="flex:1">
              <span>产地</span>
              <input class="ipt" placeholder="如：贵州仁怀" v-model="spuForm.origin" />
            </span>
          </div>
          <div class="frow">
            <span class="fld" style="flex:1">
              <span>规格 / SKU</span>
              <input class="ipt" placeholder="如：550ml×24" v-model="spuForm.specs" />
            </span>
            <span class="fld" style="width:90px">
              <span>单位</span>
              <input class="ipt" placeholder="箱" v-model="spuForm.unit" />
            </span>
            <span class="fld" style="width:120px">
              <span>参考进价</span>
              <input class="ipt" placeholder="¥28.50" v-model="spuForm.cost" />
            </span>
            <span class="fld" style="width:120px">
              <span>参考售价</span>
              <input class="ipt" placeholder="¥36.00" v-model="spuForm.price" />
            </span>
          </div>
          <div class="frow">
            <span class="fld" style="width:var(--rbac-perm-col-w)">
              <span>状态</span>
              <select class="fsel" v-model="spuForm.status">
                <option value="APPROVED">已发布</option>
                <option value="PENDING">审核中</option>
                <option value="OFFLINE">已下架</option>
              </select>
            </span>
            <span class="fld" style="width:var(--rbac-perm-col-w)">
              <span>数据来源</span>
              <select class="fsel" v-model="spuForm.source">
                <option value="MANUAL">平台运营录入</option>
                <option value="IMPORT">供应商提交</option>
                <option value="OPEN_API">接口导入</option>
              </select>
            </span>
          </div>
        </div>
      </div>
      <div class="m-ft">
        <span class="btn" @click="spuModal = false">取消</span>
        <span class="btn btn-p" :class="{ 'is-loading': spuSaving }" @click="saveSpu">保存</span>
      </div>
    </div>

    <!-- ════════ 商品详情弹窗（设计稿 sec-goods 第 2 figure · 商品详情） ════════ -->
    <div v-if="detailModal" class="ov" @click.self="detailModal = false"></div>
    <div v-if="detailModal" class="modal">
      <div class="m-hd">
        <span class="pt">商品详情 · {{ detailSpu?.name }} <span class="v16-tag lt">v1.6</span></span>
        <span class="d-x" @click="detailModal = false">✕</span>
      </div>
      <div class="m-bd">
        <div class="zx-scope">
          <!-- 主图 + 缩略图 -->
          <div style="display:flex;gap:var(--space-3)">
            <div class="v16-thumb" style="width:96px;height:96px;font-size:var(--text-xl)">图</div>
            <div style="display:flex;gap:var(--space-2);flex-wrap:wrap;align-content:flex-start">
              <span class="v16-thumb" style="width:42px;height:42px">图1</span>
              <span class="v16-thumb" style="width:42px;height:42px">图2</span>
              <span class="v16-thumb" style="width:42px;height:42px">图3</span>
            </div>
          </div>

          <div class="frow">
            <span class="fld" style="flex:1">
              <span>标准条码（GS1）</span>
              <span class="ipt">{{ detailSpu?.primaryBarcode || '—' }}</span>
            </span>
            <span class="fld" style="flex:1">
              <span>平台编码</span>
              <span class="ipt">{{ detailSpu?.spuCode || '—' }}</span>
            </span>
            <span class="fld" style="flex:1">
              <span>来源编码</span>
              <span class="ipt">{{ detailSpu?.sourceSpuCode || '—' }}</span>
            </span>
            <span class="fld" style="width:110px">
              <span>状态</span>
              <span class="sel" style="justify-content:center">
                <span class="tag" :class="spuStatusTag(detailSpu?.status || '')">{{ spuStatusLabel(detailSpu?.status || '') }}</span>
              </span>
            </span>
          </div>

          <div class="frow">
            <span class="fld" style="flex:1.4">
              <span>类目路径</span>
              <span class="ipt">{{ detailSpu?.categoryPath || detailSpu?.categoryName || '—' }}</span>
            </span>
            <span class="fld" style="flex:1">
              <span>品牌</span>
              <span class="ipt">{{ detailSpu?.brandName || '—' }}</span>
            </span>
            <span class="fld" style="width:90px">
              <span>单位</span>
              <span class="ipt">{{ detailSpu?.unit || '—' }}</span>
            </span>
          </div>

          <div class="tblwrap">
            <table class="tbl">
              <thead>
                <tr>
                  <th>SKU 规格</th>
                  <th>主条码</th>
                  <th>箱码</th>
                  <th>多单位链</th>
                  <th class="num">参考售价</th>
                </tr>
              </thead>
              <tbody>
                <tr v-if="!detailSkus.length">
                  <!-- ③ 类 #14：SKU 明细已接 getSpuApi（① #10/#14）⇒ 空态只表达"无数据"，不复述能力缺失类措辞 -->
                  <td colspan="5" class="muted">{{ detailLoading ? '加载中…' : '暂无 SKU 明细' }}</td>
                </tr>
                <tr v-for="(k, i) in detailSkus" :key="i">
                  <td>
                    <div>{{ k.specs }}</div>
                    <div class="sub">{{ k.metaText }}</div>
                  </td>
                  <td>{{ k.skuCode }}</td>
                  <td>{{ k.boxBarcode }}</td>
                  <td>{{ k.unitsText }}</td>
                  <td class="num">
                    <div>¥{{ k.price }}</div>
                    <div class="sub">{{ k.priceRange }}</div>
                  </td>
                </tr>
              </tbody>
            </table>
          </div>

          <div class="frow">
            <span class="fld" style="flex:1">
              <span>属性：产地</span>
              <span class="ipt">{{ detailSpu?.origin || '—' }}</span>
            </span>
            <span class="fld" style="flex:1">
              <span>属性：酒精度</span>
              <span class="ipt">{{ detailSpu?.alcoholContent || '—' }}</span>
            </span>
            <span class="fld" style="flex:1">
              <span>属性：规格</span>
              <span class="ipt">{{ detailSpu?.specs || '—' }}</span>
            </span>
          </div>

          <div class="frow">
            <span class="fld" style="flex:1">
              <span>保质期开关</span>
              <span class="ipt">{{ detailSpu?.shelfLifeOn ? '开启' : '关闭' }}</span>
            </span>
            <span class="fld" style="flex:1">
              <span>批次管理</span>
              <span class="ipt">{{ detailSpu?.batchOn ? '开启' : '关闭' }}</span>
            </span>
            <span class="fld" style="flex:1.4">
              <span>可售渠道</span>
              <span class="ipt">{{ listText(detailSpu?.saleChannels) }}</span>
            </span>
          </div>

          <div class="frow">
            <span class="fld" style="flex:1.4">
              <span>营销标签</span>
              <span class="ipt">{{ listText(detailSpu?.marketingTags) }}</span>
            </span>
            <span class="fld" style="flex:1">
              <span>同步来源</span>
              <span class="ipt">{{ detailSpu?.sourceTenantId || detailSpu?.source || '—' }}</span>
            </span>
            <span class="fld" style="flex:1">
              <span>最近同步</span>
              <span class="ipt">{{ detailSpu?.lastSyncedAt ? String(detailSpu.lastSyncedAt).replace('T', ' ').substring(0, 19) : '—' }}</span>
            </span>
          </div>

          <!-- 审核记录 -->
          <div style="border:1px solid var(--g2);border-radius:var(--radius-md);padding:var(--space-3);display:flex;flex-direction:column;gap:var(--space-2)">
            <div style="font-size:var(--text-sm);font-weight:var(--font-bold)">审核记录</div>
            <!-- 接 GET /api/platform/library/spus/:id/review-logs（C6-2-T5，C6-5 接线）：只读，按时间倒序 -->
            <div v-if="reviewLogLoading" class="muted">加载中…</div>
            <div v-else-if="reviewLogError" class="muted" style="color:var(--color-danger)">数据加载失败：{{ reviewLogError }}</div>
            <div v-else-if="detailReviewLogs.length === 0" class="muted">暂无审核记录</div>
            <div v-else style="display:flex;flex-direction:column;gap:6px;font-size:var(--text-sm)">
              <div
                v-for="log in detailReviewLogs"
                :key="log.id ?? log.createdAt"
                style="display:flex;gap:8px;flex-wrap:wrap;align-items:baseline"
              >
                <b>{{ log.actionLabel }}</b>
                <span class="muted">{{ log.statusText }}</span>
                <span class="muted">{{ log.operatorName }}</span>
                <span class="muted">{{ log.createdAt }}</span>
                <span v-if="log.reason" class="muted">原因：{{ log.reason }}</span>
              </div>
            </div>
          </div>

          <!-- 调取热度 -->
          <div style="display:flex;align-items:center;gap:var(--space-3);border:1px solid var(--color-primary-soft);background:var(--color-primary-bg);border-radius:var(--radius-md);padding:var(--space-3)">
            <div style="flex:1">
              <div style="font-size:var(--text-xs);color:var(--g5)">累计被调取</div>
              <div style="font-size:var(--text-xl);font-weight:var(--font-semibold);color:var(--color-primary)">{{ detailSpu?.hitCount ?? '—' }} 次</div>
            </div>
            <div style="flex:1.6">
              <div style="font-size:var(--text-xs);color:var(--g5)">近期调取租户（脱敏）</div>
              <div class="muted">—</div>
            </div>
          </div>
        </div>
      </div>
      <div class="m-ft">
        <span class="btn btn-p" @click="detailSpu && openSpuModal(detailSpu)">编辑商品</span>
        <!-- S3-111 ②：详情页上下架按当前状态给出唯一合法方向（后端仅 APPROVED↔OFFLINE） -->
        <span v-if="detailSpu?.status === 'APPROVED'" class="btn btn-d" @click="offlineSpu(detailSpu)">下架</span>
        <span v-else-if="detailSpu?.status === 'OFFLINE'" class="btn" @click="relistSpu(detailSpu)">重新上架</span>
      </div>
    </div>
  </div>
</template>

<script setup lang="ts">
import { ref, reactive, computed, onMounted } from 'vue'
import { useRouter } from 'vue-router'
import { ElMessage, ElMessageBox } from 'element-plus'
import {
  listSpusApi, createSpuApi, updateSpuApi, deleteSpuApi,
  getSpuApi, approveSpuApi, rejectSpuApi, offlineSpuApi, relistSpuApi,
  listCategoriesApi, type PlatformCategoryItem,
  listBrandsApi,
  getCallStatsApi, getCallRankApi, getCallTrendApi, listSpuReviewLogsApi,
  type SpuListItem, type BrandItem, type SkuItem,
} from '../../api/library'
import {
  formatCategoryDistNote,
  formatMonthCallText,
  formatRankSummary,
  normalizeCallStats,
  normalizeCallTrend,
  normalizeReviewLogs,
  normalizeTenantRank,
  resolveBlockState,
  toTrendPolyline,
  unwrapApiData,
  type CallStatsView,
  type ReviewLogRow,
  type TenantRankRow,
  type TrendPoint,
} from './library-stats'
import LibraryBrands from './LibraryBrands.vue'

const router = useRouter()
const activeTab = ref<'spu' | 'category' | 'brand' | 'stats' | 'review'>('spu')

/* ───────── KPI 汇总 + ④ 调取统计（C6-5：接 C6-4-1 已就绪的 3 条只读端点） ───────── */
// ① GET /platform/library/stats       → KPI「本月租户调取」+ unavailable[]（显式声明无载体维度）
// ② GET /platform/library/stats/rank  → 租户调取排行 Top10
// ③ GET /platform/library/stats/trend → 近 30 天日调取次数
// 「商品总量 / 品牌数 / 待审核」后端无汇总端点 ⇒ 保持 —（不用假数）；「类目数」走 categoryRows（S3-111 ①）
const callStats = ref<CallStatsView | null>(null)
const statsError = ref<string | null>(null)
const tenantRank = ref<TenantRankRow[]>([])
const rankLoading = ref(false)
const rankError = ref<string | null>(null)
const trend = ref<TrendPoint[]>([])
const trendLoading = ref(false)
const trendError = ref<string | null>(null)

const kpiMonthCallText = computed(() =>
  statsError.value ? '加载失败' : formatMonthCallText(callStats.value?.monthCallCount ?? null)
)
const rankSummaryText = computed(() =>
  formatRankSummary(tenantRank.value, callStats.value?.monthCallCount ?? null)
)
const trendPoints = computed(() => toTrendPolyline(trend.value))
const categoryDistNote = computed(() => formatCategoryDistNote(callStats.value))
const rankState = computed(() =>
  resolveBlockState({ loading: rankLoading.value, error: rankError.value, hasData: tenantRank.value.length > 0 })
)
const trendState = computed(() =>
  resolveBlockState({ loading: trendLoading.value, error: trendError.value, hasData: trend.value.length > 0 })
)

/* ───────── 类目只读聚合（S3-111 ①：KPI「类目数」的真值来源） ───────── */
const categoryRows = ref<PlatformCategoryItem[]>([])
const categoryLoading = ref(false)
/**
 * KPI「类目数」口径 = 接口返回数组长度（= 聚合表格行数 = 「租户 × 类目」组合数）。
 * 与展示一致：② 类目子 Tab 逐行渲染该数组，因此「KPI 值 === 表格行数」可直接点数核对。
 * （categoryId 为租户内唯一，故「按 categoryId 去重」与数组长度同值，二者不需另行相减。）
 */
const categoryTotal = computed(() => categoryRows.value.length)

async function fetchCategories() {
  categoryLoading.value = true
  try {
    const res: any = await listCategoriesApi()
    const data: any = res?.data ?? res
    categoryRows.value = Array.isArray(data) ? data : []
  } catch {
    /* 类目聚合失败不阻断主列表：KPI 与 ② 子 Tab 回到空态，不造假值 */
    categoryRows.value = []
  } finally {
    categoryLoading.value = false
  }
}

/* ───────── ① SPU 列表（沿用现有接口） ───────── */
const spuList = ref<SpuListItem[]>([])
const spuLoading = ref(false)
const spuTotal = ref(0)
const spuPage = ref(1)
const spuPageSize = ref(20)
const spuTotalPages = computed(() => Math.max(1, Math.ceil(spuTotal.value / spuPageSize.value)))
const spuFilter = reactive({ keyword: '', status: undefined as string | undefined, brandId: undefined as number | undefined })

const brandOptions = ref<BrandItem[]>([])

async function fetchBrandsForFilter() {
  try {
    const res: any = await listBrandsApi({ page: 1, pageSize: 9999 })
    const data = res.data || res
    brandOptions.value = data.records || data.list || []
  } catch {
    /* 下拉选项加载失败不阻断主列表 */
  }
}

async function fetchSpus() {
  spuLoading.value = true
  try {
    const res: any = await listSpusApi({
      page: spuPage.value,
      pageSize: spuPageSize.value,
      keyword: spuFilter.keyword || undefined,
      status: spuFilter.status,
      brandId: spuFilter.brandId,
    })
    const data = res.data || res
    spuList.value = data.records || data.list || []
    spuTotal.value = data.total || 0
  } catch (e: any) {
    ElMessage.error(e?.message || '加载商品失败')
  } finally {
    spuLoading.value = false
  }
}
function searchSpus() {
  spuPage.value = 1
  fetchSpus()
}

const SPU_STATUS: Record<string, { label: string; tag: string }> = {
  APPROVED: { label: '已发布', tag: 'tag-g' },
  PENDING: { label: '审核中', tag: 'tag-o' },
  REJECTED: { label: '已拒绝', tag: 'tag-r' },
  OFFLINE: { label: '已下架', tag: 'tag-gy' },
}
function spuStatusLabel(s: string) {
  return (SPU_STATUS[s] || { label: s || '—' }).label
}
function spuStatusTag(s: string) {
  return (SPU_STATUS[s] || { tag: 'tag-gy' }).tag
}

const SPU_SOURCE: Record<string, { label: string; cls: string }> = {
  MANUAL: { label: '平台运营录入', cls: 'pub' },
  IMPORT: { label: '供应商提交', cls: 'cus' },
  OPEN_API: { label: '接口导入', cls: 'cus' },
  AI: { label: 'AI 采集', cls: 'cus' },
  ARCHIVE_SYNC: { label: '商品档案同步', cls: 'pub' },
}
function spuSourceLabel(s: string) {
  return (SPU_SOURCE[s] || { label: s || '—' }).label
}
function spuSourceClass(s: string) {
  return (SPU_SOURCE[s] || { cls: 'pub' }).cls
}

function listText(raw: unknown): string {
  if (Array.isArray(raw)) return raw.filter(Boolean).join(' / ') || '—'
  if (typeof raw === 'string') {
    const text = raw.trim()
    if (!text) return '—'
    try {
      const parsed = JSON.parse(text)
      if (Array.isArray(parsed)) return parsed.filter(Boolean).join(' / ') || '—'
      return String(parsed ?? '—')
    } catch {
      return text
    }
  }
  return raw == null ? '—' : String(raw)
}

/* ───────── 商品详情弹窗（设计稿 sec-goods 第 2 figure） ───────── */
const detailModal = ref(false)
const detailSpu = ref<any>(null)
const detailSkus = ref<any[]>([])
const detailLoading = ref(false)
const detailReviewLogs = ref<ReviewLogRow[]>([])
const reviewLogLoading = ref(false)
const reviewLogError = ref<string | null>(null)

/**
 * 审核流水：`GET /api/platform/library/spus/:id/review-logs`（C6-2-T5，只读）
 * 与详情并行走（详情弹窗不因流水慢而白屏）；失败 ⇒ 错误态，空集 ⇒ "暂无审核记录"。
 */
async function fetchSpuReviewLogs(spuId: number) {
  reviewLogLoading.value = true
  reviewLogError.value = null
  detailReviewLogs.value = []
  try {
    const res: any = await listSpuReviewLogsApi(spuId)
    detailReviewLogs.value = normalizeReviewLogs(requirePayload(res))
  } catch (e: any) {
    reviewLogError.value = e?.message || '审核流水加载失败'
  } finally {
    reviewLogLoading.value = false
  }
}

/**
 * ③ 类 #14 + ① 类 #10/#14 接线：详情与 SKU 明细改走 `GET /api/platform/library/spus/:id`
 * （backend/src/routes/platform-library.routes.ts:20 → controller.getSpu → library.service.ts:353 getSpuById 返回 {...spu, skus}）。
 * 先用列表行数据立即渲染骨架（不造假字段），随后用接口返回覆盖；接口失败保持"—"并提示。
 */
async function openDetail(s: SpuListItem) {
  if (!s?.id) return
  detailSpu.value = s
  detailSkus.value = []
  detailReviewLogs.value = []
  reviewLogError.value = null
  detailModal.value = true
  detailLoading.value = true
  void fetchSpuReviewLogs(s.id)
  try {
    const res: any = await getSpuApi(s.id)
    const data: any = res?.data || res
    if (!data) return
    detailSpu.value = data
    detailSkus.value = (data.skus || []).map((k: any) => ({
      specs: [k.volume, k.packaging].filter(Boolean).join(' ') || k.skuName || '—',
      metaText: [
        k.sourceSkuCode ? `来源 ${k.sourceSkuCode}` : '',
        k.temperature === 'CHILLED' ? '冷藏' : '常温',
        k.traceEnabled ? '启用追溯' : '',
        k.warningThreshold ? `预警 ${k.warningThreshold}` : '',
        k.safetyStock ? `安全库存 ${k.safetyStock}` : '',
      ].filter(Boolean).join(' · ') || '—',
      skuCode: k.barcode || k.skuCode || '—',
      boxBarcode: k.boxBarcode || '—',
      unitsText: (k.units || [])
        .map((u: any) => `${u.unitName}×${Number(u.ratio || 1)}${u.barcode ? `(${u.barcode})` : ''}${u.retailPrice != null ? ` ¥${u.retailPrice}` : ''}`)
        .join(' / ') || [k.baseUnit, k.boxUnit].filter(Boolean).join(' / ') || '—',
      price: k.retailPrice ?? data.suggestedRetailPrice ?? '—',
      priceRange: [
        k.costPrice != null ? `成本 ¥${k.costPrice}` : '',
        k.wholesalePrice != null ? `批发 ¥${k.wholesalePrice}` : '',
        k.storePrice != null ? `门店 ¥${k.storePrice}` : '',
        k.miniappPrice != null ? `小程序 ¥${k.miniappPrice}` : '',
      ].filter(Boolean).join(' · ') || '—',
    }))
  } catch (e: any) {
    ElMessage.error(e?.message || '商品详情加载失败')
  } finally {
    detailLoading.value = false
  }
}

/* ───────── 录入/编辑商品（沿用现有接口） ───────── */
const spuModal = ref(false)
const editingSpuId = ref<number | null>(null)
const spuSaving = ref(false)
const spuForm = reactive({
  name: '', spuCode: '', brandId: null as number | null, categoryName: '', origin: '', specs: '', unit: '',
  cost: '', price: '', status: 'APPROVED', source: 'MANUAL',
})
function openSpuModal(s?: SpuListItem) {
  if (s) {
    editingSpuId.value = s.id
    Object.assign(spuForm, {
      name: s.name, spuCode: s.spuCode || '', brandId: s.brandId ?? null,
      categoryName: s.categoryName || s.categoryPath || '', origin: s.origin || '', specs: s.specs || '',
      unit: s.unit || '', cost: '', price: '', status: s.status, source: s.source,
    })
  } else {
    editingSpuId.value = null
    Object.assign(spuForm, {
      name: '', spuCode: '', brandId: null, categoryName: '', origin: '', specs: '', unit: '',
      cost: '', price: '', status: 'APPROVED', source: 'MANUAL',
    })
  }
  spuModal.value = true
}
async function saveSpu() {
  if (!spuForm.name) {
    ElMessage.warning('请输入商品名称')
    return
  }
  spuSaving.value = true
  try {
    const payload: any = {
      name: spuForm.name,
      brandId: spuForm.brandId,
      categoryName: spuForm.categoryName || undefined,
      categoryPath: spuForm.categoryName || undefined,
      origin: spuForm.origin || undefined,
      specs: spuForm.specs,
      unit: spuForm.unit || undefined,
      skus: [] as Partial<SkuItem>[],
    }
    if (editingSpuId.value) {
      await updateSpuApi(editingSpuId.value, payload)
      ElMessage.success('更新商品成功')
    } else {
      await createSpuApi(payload)
      ElMessage.success('录入商品成功')
    }
    spuModal.value = false
    fetchSpus()
  } catch (e: any) {
    ElMessage.error(e?.message || '保存失败')
  } finally {
    spuSaving.value = false
  }
}
async function removeSpu(s: SpuListItem) {
  try {
    await ElMessageBox.confirm(`确定删除商品『${s.name}』吗？已下架且无租户调取记录才可物理删除。`, '确认删除', { type: 'warning', confirmButtonText: '删除', cancelButtonText: '取消' })
  } catch {
    return
  }
  try {
    await deleteSpuApi(s.id)
    ElMessage.success('删除成功')
    fetchSpus()
  } catch (e: any) {
    ElMessage.error(e?.message || '删除失败')
  }
}

/* ───────── ④ 调取统计取数（C6-5 接线；归一化在 library-stats.ts，单一实现） ───────── */
/** 响应体必须是对象：拿不到数据体 ⇒ 走错误态（不得静默成"暂无数据"） */
function requirePayload(raw: unknown): Record<string, unknown> {
  const payload: any = unwrapApiData(raw)
  if (!payload || typeof payload !== 'object') throw new Error('响应数据缺失')
  return payload
}

async function fetchCallStats() {
  try {
    const res: any = await getCallStatsApi()
    callStats.value = normalizeCallStats(requirePayload(res))
    statsError.value = null
  } catch (e: any) {
    // 失败必须显式上屏：路径写错 / 后端 500 都应看到"加载失败"，而不是 0 或"暂无数据"
    callStats.value = null
    statsError.value = e?.message || '调取统计加载失败'
  }
}

async function fetchTenantRank() {
  rankLoading.value = true
  try {
    const res: any = await getCallRankApi()
    tenantRank.value = normalizeTenantRank(requirePayload(res))
    rankError.value = null
  } catch (e: any) {
    tenantRank.value = []
    rankError.value = e?.message || '租户调取排行加载失败'
  } finally {
    rankLoading.value = false
  }
}

async function fetchTrend() {
  trendLoading.value = true
  try {
    const res: any = await getCallTrendApi(30)
    trend.value = normalizeCallTrend(requirePayload(res))
    trendError.value = null
  } catch (e: any) {
    trend.value = []
    trendError.value = e?.message || '调取趋势加载失败'
  } finally {
    trendLoading.value = false
  }
}

/* ───────── ⑤ 审核队列（① 类 #20 接线：数据源 = 商品库 PENDING 队列） ───────── */
/**
 * 后端没有 `/platform/library/reviews`：审核队列即 `GET /api/platform/library/spus?status=PENDING`
 * （backend/src/routes/platform-library.routes.ts:14 + library.service.ts:293-295 `s.status = ?`），
 * 审核动作 = `PUT /api/platform/library/spus/:id/status`（同 #21/D1 的真实端点）。
 * "AI 置信度"列无载体（t_library_spu 无 ai_confidence 列，见 C6-0 §4.4-C3）⇒ 显示 —，不伪造分数。
 */
const reviewList = ref<any[]>([])
const reviewTotal = ref(0)
const reviewPage = ref(1)
const reviewPageSize = ref(20)
const reviewTotalPages = computed(() => Math.max(1, Math.ceil(reviewTotal.value / reviewPageSize.value)))

async function fetchReviewQueue() {
  try {
    const res: any = await listSpusApi({ page: reviewPage.value, pageSize: reviewPageSize.value, status: 'PENDING' })
    const data = res?.data || res
    const records: SpuListItem[] = data?.records || data?.list || []
    reviewList.value = records.map((r) => ({
      id: r.id,
      submitTime: r.createdAt ? String(r.createdAt).replace('T', ' ').substring(5, 16) : '—',
      name: r.name,
      barcode: '—',
      category: '—',
      source: spuSourceLabel(r.source),
      confidence: null,
      submitter: r.brandName || '—',
      raw: r,
    }))
    reviewTotal.value = data?.total ?? records.length
  } catch {
    reviewList.value = []
    reviewTotal.value = 0
  }
}
function goReviewPage(p: number) {
  if (p < 1 || p > reviewTotalPages.value || p === reviewPage.value) return
  reviewPage.value = p
  fetchReviewQueue()
}
async function approveReview(r: any) {
  if (!r?.id) return
  try {
    await ElMessageBox.confirm(`确定通过『${r.name}』的审核？`, '确认通过', { type: 'success' })
  } catch {
    return
  }
  try {
    await approveSpuApi(r.id)
    ElMessage.success('已通过审核')
    fetchReviewQueue()
    fetchSpus()
  } catch (e: any) {
    ElMessage.error(e?.message || '操作失败')
  }
}
async function rejectReview(r: any) {
  if (!r?.id) return
  let reason = ''
  try {
    const res: any = await ElMessageBox.prompt('请填写驳回原因（模板化原因：条码无法核验 / 图片不合规 / 类目挂载错误 / 与现有商品重复）', '驳回商品', {
      inputPlaceholder: '驳回原因',
      inputValidator: (v: string) => (v && v.trim() ? true : '请填写驳回原因'),
    })
    reason = String(res?.value || '').trim()
  } catch {
    return
  }
  try {
    await rejectSpuApi(r.id, { reason })
    ElMessage.success('已提交驳回')
    fetchReviewQueue()
    fetchSpus()
  } catch (e: any) {
    ElMessage.error(e?.message || '操作失败')
  }
}
async function batchApproveReview() {
  const ids = reviewList.value.map((r) => r.id).filter(Boolean)
  if (ids.length === 0) {
    ElMessage.warning('当前页没有待审核商品')
    return
  }
  try {
    await ElMessageBox.confirm(`确定批量通过当前页的 ${ids.length} 条商品审核吗？此操作不可撤销。`, '批量确认通过', {
      type: 'warning',
      confirmButtonText: '全部通过',
    })
  } catch {
    return
  }
  let success = 0
  let failed = 0
  for (const id of ids) {
    try {
      await approveSpuApi(id)
      success++
    } catch {
      failed++
    }
  }
  ElMessage.success(`批量通过完成：成功 ${success} 条，失败 ${failed} 条`)
  fetchReviewQueue()
  fetchSpus()
}

/** 未接入操作的诚实提示：不使用"能力缺失"类措辞（避免与"后端已有能力、仅差接线"混淆） */
function todo(act: string) {
  ElMessage.warning(`${act}：尚未接入（不产生任何数据变更）`)
}

/**
 * ③-a #21 「批量导入 Excel」接线：跳转既有真实导入页（模板下载 / 文件解析 / 逐行 createSpuApi 均真实调用）
 */
function goImport() {
  router.push('/library/import')
}

/**
 * S3-111 ② 上下架接线（S3-110 ② 已放开后端状态机）：
 * 唯一端点 `PUT /api/platform/library/spus/:id/status`（platform-library.routes.ts:42），
 * 流转表（library.service.ts:561-565）只允许 `APPROVED ↔ OFFLINE`——
 * PENDING → OFFLINE / APPROVED → REJECTED 仍 400，故前端只对合法起点展示对应动作。
 */
async function offlineSpu(s: Pick<SpuListItem, 'id' | 'name' | 'status'> | null | undefined) {
  if (!s?.id) return
  if (s.status !== 'APPROVED') {
    ElMessage.warning(`下架：仅「已发布」商品可下架（当前状态：${spuStatusLabel(s.status)}）`)
    return
  }
  try {
    await ElMessageBox.confirm(`确定下架『${s.name}』？下架后租户检索侧不再可见（数据保留，可重新上架）。`, '确认下架', {
      type: 'warning',
      confirmButtonText: '下架',
    })
  } catch {
    return
  }
  try {
    await offlineSpuApi(s.id)
    ElMessage.success('已下架')
    syncDetailStatus(s.id, 'OFFLINE')
    fetchSpus()
  } catch (e: any) {
    ElMessage.error(e?.message || '下架失败')
  }
}

/** OFFLINE → APPROVED（重新上架）：与下架同一端点，仅 OFFLINE 态可调 */
async function relistSpu(s: Pick<SpuListItem, 'id' | 'name' | 'status'> | null | undefined) {
  if (!s?.id) return
  if (s.status !== 'OFFLINE') {
    ElMessage.warning(`重新上架：仅「已下架」商品可上架（当前状态：${spuStatusLabel(s.status)}）`)
    return
  }
  try {
    await ElMessageBox.confirm(`确定重新上架『${s.name}』？上架后回到「已发布」状态。`, '确认重新上架', {
      type: 'success',
      confirmButtonText: '重新上架',
    })
  } catch {
    return
  }
  try {
    await relistSpuApi(s.id)
    ElMessage.success('已重新上架')
    syncDetailStatus(s.id, 'APPROVED')
    fetchSpus()
  } catch (e: any) {
    ElMessage.error(e?.message || '上架失败')
  }
}

/** 详情抽屉打开时同步其状态，避免「刚下架的商品在详情里仍显示可下架」 */
function syncDetailStatus(id: number, status: string) {
  if (detailSpu.value?.id === id) detailSpu.value = { ...detailSpu.value, status }
}

onMounted(() => {
  fetchBrandsForFilter()
  fetchSpus()
  fetchReviewQueue()
  fetchCategories()
  fetchCallStats()
  fetchTenantRank()
  fetchTrend()
})
</script>

<style scoped>
.goods-page { color: var(--ink); }

/* 功能性下拉（原生 select，沿用令牌，避免与 .sel 的 ::after 箭头重复） */
.fsel {
  border: 1px solid var(--ctl-border);
  border-radius: var(--ctl-radius);
  padding: var(--ctl-ipt-padding);
  font-size: var(--ctl-font-size);
  color: var(--ink);
  background: var(--bg-card);
  min-width: 0;
  width: 100%;
}

/* 5 列 KPI 网格（设计稿 grid-template-columns:repeat(5,1fr)，components.css 仅有 g6，按令牌补 g5） */
.g5 { display: grid; grid-template-columns: repeat(5, 1fr); gap: var(--space-3); }

/* 调取机制策略卡（设计稿 行2430：边框/圆角/白底，按令牌实现） */
.strat-card {
  border: 1px solid var(--g2);
  border-radius: var(--radius-lg);
  padding: var(--space-3);
  background: var(--bg-card);
}
.strat-hd {
  display: flex;
  align-items: center;
  gap: var(--space-1);
  font-size: var(--text-sm);
  font-weight: var(--font-bold);
}

/* 数据来源标签（设计稿 .v11-src，components.css 未移植，按令牌实现） */
.v11-src {
  display: inline-flex;
  align-items: center;
  gap: var(--tag-gap);
  font-size: var(--tag-font-size);
  line-height: 1;
  padding: var(--tag-padding);
  border-radius: var(--radius-full);
  white-space: nowrap;
}
.v11-src.pub { background: var(--g1); color: var(--g5); }
.v11-src.cus { background: var(--color-primary-bg); border: 1px solid var(--color-primary-soft); color: var(--color-primary-hover); font-weight: var(--font-medium); }

/* v1.6 修订标注（设计稿 .v16-tag / .v16-thumb，components.css 未移植，按令牌实现） */
.v16-tag {
  display: inline-flex;
  align-items: center;
  font-size: var(--ctrl-caret-size);
  line-height: 1;
  padding: 2px 6px;
  border-radius: var(--radius-full);
  background: var(--color-primary);
  color: var(--text-inverse);
  font-weight: var(--font-semibold);
  letter-spacing: var(--ver-tag-tracking);
  vertical-align: var(--ver-tag-valign);
  white-space: nowrap;
}
.v16-tag.lt {
  background: var(--color-primary-bg);
  color: var(--color-primary-hover);
  border: 1px solid var(--color-primary-soft);
}
.v16-thumb {
  display: inline-grid;
  place-items: center;
  width: 24px;
  height: 24px;
  border-radius: var(--radius-sm);
  background: linear-gradient(135deg, var(--color-primary-bg), var(--color-primary-soft));
  color: var(--chart-1-soft);
  font-size: var(--text-xs);
  flex: none;
}

/* 弹窗（设计稿 .ov / .modal / .m-hd / .m-bd / .m-ft / .d-x，components.css 未移植，按令牌实现） */
.ov { position: fixed; inset: 0; background: var(--overlay-bg); z-index: 30; }
.modal {
  position: fixed; z-index: 31; left: 50%; top: 50%;
  transform: translate(-50%, -50%);
  width: var(--modal-width); max-width: 92%; max-height: 88%;
  background: var(--bg-card); border-radius: var(--radius-2xl);
  box-shadow: var(--modal-shadow); display: flex; flex-direction: column; overflow: hidden;
}
.m-hd { display: flex; align-items: center; justify-content: space-between; padding: var(--space-3) var(--space-4); border-bottom: 1px solid var(--g2); flex: none; }
.m-hd .pt { font-size: var(--text-md); font-weight: var(--font-bold); }
.d-x { color: var(--g4); font-size: var(--text-lg); line-height: 1; padding: var(--space-1) var(--space-2); border-radius: var(--radius-sm); cursor: pointer; }
.d-x:hover { background: var(--g0); color: var(--g6); }
.m-bd { padding: var(--space-4); overflow-y: auto; display: grid; gap: var(--space-3); }
.m-ft { border-top: 1px solid var(--g2); padding: var(--space-3) var(--space-4); display: flex; justify-content: flex-end; gap: var(--space-2); background: var(--g0); flex: none; }
</style>
