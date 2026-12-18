<template>
    <view
        class="zx-product-archive-detail"
        data-zxform-component="ZxProductArchiveDetail"
        :data-zxform-template="templateTag"
    >
        <scroll-view class="content-area" scroll-y>
            <view class="content-inner" :class="{ locked: !editable }">
                <!-- 基本信息：字段来自 product.archive 模板 basic 分区 -->
                <view class="pd-group" v-if="hasSection('basic')" data-zx-section="basic">
                    <view class="pd-gtitle"><text class="gt-bar"></text><text>{{ sectionTitle('basic', '基本信息') }}</text></view>
                    <view class="pd-basic">
                        <view class="pd-thumb" :style="form.mainImage ? '' : { background: thumbTint, color: thumbColor }" @tap="onThumbTap" data-zx-field="mainImage">
                            <image v-if="form.mainImage" class="pd-thumb-img" :src="form.mainImage" mode="aspectFill" />
                            <text v-else class="ph">{{ (form.name || '商').charAt(0) }}</text>
                            <view class="pd-add">+</view>
                        </view>
                        <view class="pd-basic-fields">
                            <view class="f-row static" v-if="hasField('spuName')">
                                <text class="f-label">{{ fieldLabel('spuName', '商品名称') }}</text>
                                <input class="f-input" v-model="form.name" placeholder="请输入商品名称" placeholder-class="f-ph" @input="markField('name')" data-zx-field="spuName" />
                            </view>
                            <view class="f-row static" v-if="hasField('skuCode')">
                                <text class="f-label">{{ fieldLabel('skuName', '规格名称') }}</text>
                                <input class="f-input" v-model="skuName" placeholder="规格名称" placeholder-class="f-ph" @input="markField('skuName')" />
                            </view>
                            <view class="f-row static" :class="{ 'f-row--active': dropOpen === 'brand' }" @tap="toggleDrop('brand')" v-if="hasField('brandName')">
                                <text class="f-label">{{ fieldLabel('brandName', '商品品牌') }}</text>
                                <text class="f-value" :class="{ 'f-value--ph': !form.brandName }">{{ form.brandName || '请选择' }}</text>
                                <view class="f-arrow" :class="{ 'f-arrow--up': dropOpen === 'brand' }"></view>
                            </view>
                            <view v-if="editable && dropOpen === 'brand'" class="f-drop">
                                <view class="f-drop-list">
                                    <view class="f-drop-item" :class="{ 'f-drop-item--sel': form.brandName === b.name }" v-for="b in brandOptions" :key="b.id" @tap="pickBrand(b.name)">
                                        <text>{{ b.name }}</text>
                                        <check-icon v-if="form.brandName === b.name" class="f-drop-ck" />
                                    </view>
                                    <view v-if="!brandOptions.length" class="f-drop-empty">暂无品牌库数据，可直接输入自定义品牌</view>
                                </view>
                                <view class="f-drop-custom">
                                    <input class="f-input" v-model="brandCustom" placeholder="自定义品牌" placeholder-class="f-ph" confirm-type="done" @confirm="pickBrand(brandCustom)" />
                                    <view class="f-drop-custom-btn" @tap="pickBrand(brandCustom)">确定</view>
                                </view>
                            </view>
                            <view class="f-row static" @tap="openCatPicker" v-if="hasField('categoryName')">
                                <text class="f-label">{{ fieldLabel('categoryName', '商品分类') }}</text>
                                <text class="f-value" :class="{ 'f-value--ph': !form.categoryName }">{{ form.categoryName || '请选择' }}</text>
                                <view class="f-arrow"></view>
                            </view>
                        </view>
                    </view>
                    <view class="pd-image-actions" v-if="editable && imagePanelOpen">
                        <view class="pd-image-action" @tap="pickImage('camera')">拍照</view>
                        <view class="pd-image-action" @tap="pickImage('album')">从相册选择</view>
                        <view class="pd-image-action" @tap="inputImageLink">输入图片链接</view>
                        <view class="pd-image-action pd-image-action--danger" v-if="form.mainImage" @tap="clearImage">删除主图</view>
                    </view>
                    <view class="pd-image-link" v-if="editable && imageLinkOpen">
                        <input
                            class="f-input pd-image-link-input"
                            v-model="imageLinkInput"
                            placeholder="请输入图片链接"
                            placeholder-class="f-ph"
                            @confirm="applyImageLink"
                        />
                        <view class="pd-image-link-btn" @tap="applyImageLink">确定</view>
                        <view class="pd-image-link-btn pd-image-link-btn--ghost" @tap="imageLinkOpen = false">取消</view>
                    </view>
                    <view class="f-row static" :class="{ 'f-row--active': dropOpen === 'spec' }" @tap="toggleDrop('spec')" v-if="hasField('specs')">
                        <text class="f-label">{{ fieldLabel('specs', '规格/净含量') }}</text>
                        <text class="f-value" :class="{ 'f-value--ph': !form.specs }">{{ form.specs || '请选择' }}</text>
                        <view class="f-arrow" :class="{ 'f-arrow--up': dropOpen === 'spec' }"></view>
                    </view>
                    <view v-if="editable && dropOpen === 'spec'" class="f-drop">
                        <view class="f-drop-list">
                            <view class="f-drop-item" :class="{ 'f-drop-item--sel': form.specs === s }" v-for="s in specOptions" :key="s" @tap="pickSpec(s)">
                                <text>{{ s }}</text>
                                <check-icon v-if="form.specs === s" class="f-drop-ck" />
                            </view>
                            <view v-if="!specOptions.length" class="f-drop-empty">暂无规格库数据，可直接输入自定义规格</view>
                        </view>
                        <view class="f-drop-custom">
                            <input class="f-input" v-model="specCustom" placeholder="自定义规格" placeholder-class="f-ph" confirm-type="done" @confirm="pickSpec(specCustom)" />
                            <view class="f-drop-custom-btn" @tap="pickSpec(specCustom)">确定</view>
                        </view>
                    </view>
                    <view class="f-row static" :class="{ 'f-row--active': dropOpen === 'unit' }" @tap="toggleDrop('unit')" v-if="hasField('mainUnit')">
                        <text class="f-label">{{ fieldLabel('mainUnit', '主单位') }}</text>
                        <text class="f-value" :class="{ 'f-value--ph': !form.unit }">{{ form.unit || '请选择' }}</text>
                        <view class="f-arrow" :class="{ 'f-arrow--up': dropOpen === 'unit' }"></view>
                    </view>
                    <view v-if="editable && dropOpen === 'unit'" class="f-drop">
                        <view class="f-drop-list">
                            <view
                                class="f-drop-item"
                                :class="{ 'f-drop-item--sel': form.unit === u.name, 'f-drop-item--used': usedUnitNames.includes(u.name) }"
                                v-for="u in unitOptions"
                                :key="u.id"
                                @tap="!usedUnitNames.includes(u.name) && pickUnit(u.name)"
                            >
                                <text>{{ u.name }}</text>
                                <check-icon v-if="form.unit === u.name" class="f-drop-ck" />
                                <text v-else-if="usedUnitNames.includes(u.name)" class="f-drop-used-tag">已用作辅单位</text>
                            </view>
                            <view v-if="!unitOptions.length" class="f-drop-empty">暂无单位库数据，可直接输入自定义单位</view>
                        </view>
                        <view class="f-drop-custom">
                            <input class="f-input" v-model="unitCustom" placeholder="自定义单位，如「听」「提」" placeholder-class="f-ph" confirm-type="done" @confirm="pickUnit(unitCustom)" />
                            <view class="f-drop-custom-btn" @tap="pickUnit(unitCustom)">确定</view>
                        </view>
                    </view>
                    <view class="f-row static" v-if="hasField('barcode')">
                        <text class="f-label">{{ fieldLabel('barcode', '商品条码') }}</text>
                        <input class="f-input f-input--mono" v-model="form.barcode" placeholder="录入或扫描条码" placeholder-class="f-ph" @input="markField('barcode')" data-zx-field="barcode" />
                        <view class="f-scan" @tap="openScanner('base')">
                            <view class="scan-ic">
                                <view class="scan-ic-c scan-ic-c--tl"></view>
                                <view class="scan-ic-c scan-ic-c--tr"></view>
                                <view class="scan-ic-c scan-ic-c--bl"></view>
                                <view class="scan-ic-c scan-ic-c--br"></view>
                                <view class="scan-ic-line"></view>
                            </view>
                        </view>
                    </view>
                    <view class="f-row static" :class="{ 'f-row--active': dropOpen === 'origin' }" @tap="toggleDrop('origin')" v-if="hasField('origin')">
                        <text class="f-label">{{ fieldLabel('origin', '产地') }}</text>
                        <text class="f-value" :class="{ 'f-value--ph': !form.origin }">{{ form.origin || '请选择' }}</text>
                        <view class="f-arrow" :class="{ 'f-arrow--up': dropOpen === 'origin' }"></view>
                    </view>
                    <view v-if="editable && dropOpen === 'origin'" class="f-drop">
                        <view class="f-drop-list">
                            <view class="f-drop-item" :class="{ 'f-drop-item--sel': form.origin === s }" v-for="s in originOptions" :key="s" @tap="pickOrigin(s)">
                                <text>{{ s }}</text>
                                <check-icon v-if="form.origin === s" class="f-drop-ck" />
                            </view>
                            <view v-if="!originOptions.length" class="f-drop-empty">暂无产地库数据，可直接输入自定义产地</view>
                        </view>
                        <view class="f-drop-custom">
                            <input class="f-input" v-model="originCustom" placeholder="自定义产地" placeholder-class="f-ph" confirm-type="done" @confirm="pickOrigin(originCustom)" />
                            <view class="f-drop-custom-btn" @tap="pickOrigin(originCustom)">确定</view>
                        </view>
                    </view>
                    <view class="f-row static" v-if="hasField('alcoholContent')">
                        <text class="f-label">{{ fieldLabel('alcoholContent', '酒精度') }}</text>
                        <input class="f-input f-input--mono" v-model="form.alcoholContent" placeholder="%vol，非酒类可不填" placeholder-class="f-ph" @input="markField('alcohol')" />
                        <text class="f-unit">%vol</text>
                    </view>
                    <view class="chips-row chips-row--last" v-if="hasField('status')">
                        <text class="chips-label">状态</text>
                        <view class="chip" :class="{ 'chip--on': form.status === 'ON_SALE' }" @tap="setStatus('ON_SALE')">上架</view>
                        <view class="chip" :class="{ 'chip--on': form.status === 'OFF_SALE' }" @tap="setStatus('OFF_SALE')">下架</view>
                    </view>
                </view>

                <!-- 条码与包装：模板 codes 分区全部字段 -->
                <view class="pd-group" v-if="hasSection('codes')" data-zx-section="codes">
                    <view class="pd-gtitle"><text class="gt-bar"></text><text>{{ sectionTitle('codes', '条码与包装') }}</text></view>
                    <view class="f-row static" v-if="hasField('boxBarcode')">
                        <text class="f-label">{{ fieldLabel('boxBarcode', '箱条码') }}</text>
                        <input class="f-input f-input--mono" v-model="boxBarcode" placeholder="箱条码" placeholder-class="f-ph" @input="markField('boxBarcode')" data-zx-field="boxBarcode" />
                    </view>
                    <view class="f-row static" v-if="hasField('boxUnit')">
                        <text class="f-label">{{ fieldLabel('boxUnit', '箱单位') }}</text>
                        <input class="f-input" v-model="boxUnit" placeholder="箱单位" placeholder-class="f-ph" @input="markField('boxUnit')" />
                    </view>
                    <view class="f-row static" v-if="hasField('boxRatio')">
                        <text class="f-label">{{ fieldLabel('boxRatio', '箱规') }}</text>
                        <input class="f-input f-input--mono" type="digit" v-model="boxRatioText" placeholder="1" placeholder-class="f-ph" @input="markField('boxRatio')" />
                    </view>
                    <view class="f-row static" v-if="hasField('volume')">
                        <text class="f-label">{{ fieldLabel('volume', '体积/容量') }}</text>
                        <input class="f-input" v-model="volume" placeholder="如 500ml" placeholder-class="f-ph" @input="markField('volume')" />
                    </view>
                    <view class="f-row static" v-if="hasField('packaging')">
                        <text class="f-label">{{ fieldLabel('packaging', '包装') }}</text>
                        <input class="f-input" v-model="packaging" placeholder="包装" placeholder-class="f-ph" @input="markField('packaging')" />
                    </view>
                    <view class="f-row static" v-if="hasField('temperature')">
                        <text class="f-label">{{ fieldLabel('temperature', '温层') }}</text>
                        <input class="f-input" v-model="temperature" placeholder="NORMAL" placeholder-class="f-ph" @input="markField('temperature')" />
                    </view>
                </view>

                <!-- 单位信息：模板 units 分区（unitChain 动态单位链） -->
                <view class="pd-group" v-if="hasSection('units')" data-zx-section="units">
                    <view class="pd-gtitle"><text class="gt-bar"></text><text>{{ sectionTitle('units', '单位信息') }}</text></view>
                    <view class="rt-sub" v-if="units.length > 1">辅单位换算（逐级折算，主单位在前）</view>
                    <view class="rt-empty" v-if="units.length < 2">当前只有基础单位，无需换算。添加辅单位后可逐级设置换算。</view>
                    <view class="rt-row" v-for="(u, i) in units" :key="i" v-show="i > 0">
                        <text class="rt-name">{{ u.unitName }}</text>
                        <view class="rt-eq">
                            <input class="rt-in" type="digit" :disabled="!editable" :value="abValue(i, 'a')" placeholder="1" @focus="onSubRatioFocus(i, 'a')" @input="onSubRatio(i, 'a', $event)" @blur="onSubRatioBlur(i, 'a', $event)" />
                            <text class="rt-bu">{{ units[i - 1]?.unitName }}</text>
                            <text class="rt-eqsign">=</text>
                            <input class="rt-in" type="digit" :disabled="!editable" :value="abValue(i, 'b')" placeholder="1" @focus="onSubRatioFocus(i, 'b')" @input="onSubRatio(i, 'b', $event)" @blur="onSubRatioBlur(i, 'b', $event)" />
                            <text class="rt-bu">{{ u.unitName }}</text>
                        </view>
                        <view class="rt-bcw">
                            <view class="rt-scan" v-if="editable" @tap="openScanner('unit', i)">
                                <view class="scan-ic scan-ic--sm">
                                    <view class="scan-ic-c scan-ic-c--tl"></view>
                                    <view class="scan-ic-c scan-ic-c--tr"></view>
                                    <view class="scan-ic-c scan-ic-c--bl"></view>
                                    <view class="scan-ic-c scan-ic-c--br"></view>
                                    <view class="scan-ic-line"></view>
                                </view>
                            </view>
                            <input class="rt-bc" :disabled="!editable" :value="u.barcode || ''" placeholder="条码" @input="onUnitBarcode(i, $event)" />
                        </view>
                        <view class="rt-del" v-if="editable" @tap.stop="removeUnit(i)">×</view>
                    </view>
                    <view class="rt-chain" v-if="units.length > 1">{{ chainText }}</view>
                    <view class="add-unit" v-if="editable" @tap="openUnitAddPicker">
                        <text class="add-unit-icon">＋</text>
                        <text>添加辅单位</text>
                    </view>
                </view>

                <!-- 价格信息：模板 prices 分区五档价 + 单位列 -->
                <view class="pd-group" v-if="hasSection('prices')" data-zx-section="prices">
                    <view class="pd-gtitle"><text class="gt-bar"></text><text>{{ sectionTitle('prices', '价格信息') }}</text></view>
                    <view class="pt-wrap">
                        <view class="ptable">
                            <view class="pt-tr pt-head">
                                <view class="pt-th pt-rh"></view>
                                <view class="pt-th" v-for="(u, i) in priceUnits" :key="i">
                                    <text class="pt-utag" :class="{ 'pt-utag--base': u.isBase }">{{ u.isBase ? '基础单位' : '辅单位' }}</text>
                                    <text class="pt-ubadge">{{ u.unitName }}</text>
                                </view>
                            </view>
                            <view class="pt-tr" v-for="row in priceRows" :key="row.key">
                                <view class="pt-th">{{ row.label }}</view>
                                <view class="pt-td">
                                    <input
                                        v-if="editable"
                                        class="pt-input"
                                        :value="priceForm[row.key]"
                                        type="digit"
                                        placeholder="0.00"
                                        placeholder-class="f-ph"
                                        @focus="onPriceFocus(row.key)"
                                        @input="onPriceInput(row.key, $event)"
                                    />
                                    <text v-else>{{ priceForm[row.key] || '—' }}</text>
                                </view>
                                <view class="pt-td" v-for="(u, si) in subUnits" :key="'u' + si">
                                    <input
                                        v-if="editable"
                                        class="pt-input"
                                        :value="unitCellDisplay(si, row.key)"
                                        type="digit"
                                        @focus="onUnitCellFocus(si, row.key)"
                                        @input="onUnitCellInput(si, row.key, $event)"
                                    />
                                    <text v-else>{{ unitCellDisplay(si, row.key) || '—' }}</text>
                                </view>
                            </view>
                        </view>
                    </view>
                    <view class="pt-note">主辅单位价格双向自动换算填充：修改任一单位价格，其余单位价格按换算率联动重算</view>
                    <view class="f-derived">
                        <text class="fd-label">零售毛利 / 毛利率</text>
                        <text class="fd-value fd-value--blue">{{ marginText }}</text>
                    </view>
                </view>

                <!-- 库存信息：模板 stock 分区 -->
                <view class="pd-group" v-if="hasSection('stock')" data-zx-section="stock">
                    <view class="pd-gtitle">
                        <text class="gt-bar"></text><text>{{ stockSectionTitle }}</text>
                        <text class="pd-badge" :class="stockBadgeCls">{{ stockBadgeTxt }}</text>
                    </view>
                    <view class="f-row static" v-if="hasField('availableQty')">
                        <text class="f-label">{{ stockQtyLabel }}</text>
                        <text class="f-value f-value--mono">{{ stockBreakdown }}</text>
                    </view>
                    <view class="f-row static" v-if="hasField('warningThreshold')">
                        <text class="f-label">{{ fieldLabel('warningThreshold', '预警阈值') }}</text>
                        <input
                            v-if="editable"
                            class="f-input f-input--mono"
                            type="digit"
                            :value="String(warningThreshold)"
                            placeholder="0"
                            placeholder-class="f-ph"
                            @focus="onWarningFocus"
                            @input="onWarningThreshold"
                        />
                        <text v-else class="f-value f-value--mono">{{ warningThreshold }}</text>
                        <text class="f-unit">{{ form.unit }}</text>
                    </view>
                    <view class="f-derived">
                        <text class="fd-label">按成本价计算的库存金额</text>
                        <text class="fd-value" :class="{ 'fd-value--muted': stockAmount === '¥—' }">{{ stockAmount }}</text>
                    </view>
                </view>

                <!-- 销售渠道：模板 marketing 分区 saleChannels -->
                <view class="pd-group" v-if="hasField('saleChannels')" data-zx-section="marketing">
                    <view class="pd-gtitle"><text class="gt-bar"></text><text>{{ sectionTitle('marketing', '销售渠道') }}</text></view>
                    <view class="chips-row chips-row--last">
                        <view
                            class="chip"
                            v-for="c in channelOptions"
                            :key="c.value"
                            :class="{ 'chip--on': form.saleChannels.includes(c.value) }"
                            @tap="toggleChannel(c.value)"
                        >{{ c.label }}</view>
                    </view>
                </view>

                <!-- 扩展信息：模板 basic 分区开关字段 -->
                <view class="pd-group" v-if="hasField('enabled')" data-zx-section="extended">
                    <view class="pd-gtitle"><text class="gt-bar"></text><text>扩展信息</text></view>
                    <view class="f-row static">
                        <text class="f-label">商品启用</text>
                        <text class="f-hint">停用后开单/采购选不到该商品，历史单据不受影响</text>
                        <view class="sw" :class="{ on: form.enabled }" @tap="toggleEnabled"><view class="sw-knob"></view></view>
                    </view>
                    <view class="f-row static">
                        <text class="f-label">启用追溯码</text>
                        <text class="f-hint">开单时需扫码录入追溯信息</text>
                        <view class="sw" :class="{ on: traceEnabled }" @tap="toggleTrace"><view class="sw-knob"></view></view>
                    </view>
                    <view class="f-row static">
                        <text class="f-label">保质期</text>
                        <text class="f-hint">开单时需录入生产日期与保质期</text>
                        <view class="sw" :class="{ on: form.shelfLifeOn }" @tap="toggleShelfLife"><view class="sw-knob"></view></view>
                    </view>
                    <view class="f-row static">
                        <text class="f-label">批次</text>
                        <text class="f-hint">开单时需选择商品批次</text>
                        <view class="sw" :class="{ on: form.batchOn }" @tap="toggleBatch"><view class="sw-knob"></view></view>
                    </view>
                    <view class="f-row static">
                        <text class="f-label">上架销售</text>
                        <text class="f-hint">关闭后开单时不再显示</text>
                        <view class="sw" :class="{ on: form.status === 'ON_SALE' }" @tap="toggleOnSale"><view class="sw-knob"></view></view>
                    </view>
                    <view class="f-derived"><text class="fd-label">创建时间</text><text class="fd-value">{{ createdAt }}</text></view>
                    <view class="f-derived"><text class="fd-label">更新时间</text><text class="fd-value">{{ updatedAt }}</text></view>
                </view>

                <!-- 标签与标记：模板 marketing 分区 marketingTags + basic 分区 isNew/isRecommend -->
                <view class="pd-group" v-if="hasField('marketingTags') || hasField('isNew') || hasField('isRecommend')" data-zx-section="tags">
                    <view class="pd-gtitle"><text class="gt-bar"></text><text>{{ sectionTitle('marketing', '标签与标记') }}</text></view>
                    <view class="tag-box">
                        <view class="tag-list" v-if="tags.length">
                            <view class="tag-item" v-for="(t, i) in tags" :key="i" @tap="removeTag(i)">{{ t }}<text class="rm">×</text></view>
                        </view>
                        <input class="tag-input" v-model="tagInput" placeholder="输入标签，回车添加" placeholder-class="f-ph" confirm-type="done" @confirm="addTag" />
                    </view>
                    <view class="chips-row chips-row--last">
                        <text class="chips-label">商品标记</text>
                        <view class="chip" :class="{ 'chip--on': form.isNew }" @tap="toggleNew">新品</view>
                        <view class="chip" :class="{ 'chip--on': form.isRecommend }" @tap="toggleRecommend">推荐</view>
                    </view>
                </view>
            </view>
        </scroll-view>

        <!-- 添加辅单位弹层（ZXForm 原生编辑态） -->
        <view class="qa-mask" v-if="unitPicker" @tap="unitPicker = false">
            <view class="qa-popup" @tap.stop>
                <view class="qa-header">
                    <text class="qa-title">添加辅单位</text>
                    <text class="qa-close" @tap="unitPicker = false">×</text>
                </view>
                <view class="qa-body">
                    <view class="qa-tip">从单位库中选择，或直接输入自定义单位。新辅单位接在当前最后一个单位之后，价格按换算率自动填充。</view>
                    <view class="ul-search">
                        <input class="ul-input" v-model="unitKw" placeholder="搜索单位库" confirm-type="search" />
                    </view>
                    <view class="md-chips">
                        <view
                            class="ul-chip"
                            v-for="u in unitLibFiltered"
                            :key="u"
                            :class="{ 'ul-chip--used': usedUnitNames.includes(u) }"
                            @tap="!usedUnitNames.includes(u) && addUnitByName(u)"
                        >{{ u }}</view>
                        <view v-if="!unitLibFiltered.length" class="ul-empty">单位库中没有「{{ unitKw }}」<br>可在下方自定义输入后添加</view>
                    </view>
                    <view class="md-sep"></view>
                    <view class="md-subt">自定义单位</view>
                    <view class="md-row">
                        <input class="ul-input ul-input--row" v-model="unitCustomName" placeholder="如「听」「提」「扎」" confirm-type="done" @confirm="addUnitCustom" />
                        <view class="md-add-btn" @tap="addUnitCustom">添加</view>
                    </view>
                </view>
                <view class="qa-actions">
                    <view class="qa-btn qa-btn--ghost" @tap="unitPicker = false">取消</view>
                </view>
            </view>
        </view>

        <!-- 扫码面板 -->
        <view class="qa-mask" v-if="scanner.open" @tap="closeScanner">
            <view class="qa-popup" @tap.stop>
                <view class="qa-header">
                    <text class="qa-title">扫描条码</text>
                    <text class="qa-close" @tap="closeScanner">×</text>
                </view>
                <view class="sc-cam">
                    <video id="scVideo" class="sc-video" autoplay playsinline muted :controls="false"></video>
                    <view class="sc-frame">
                        <view class="sc-c sc-c--tl"></view>
                        <view class="sc-c sc-c--tr"></view>
                        <view class="sc-c sc-c--bl"></view>
                        <view class="sc-c sc-c--br"></view>
                        <view class="sc-line"></view>
                    </view>
                </view>
                <view class="sc-tip">将条码对准取景框，识别成功后自动填入<br>正在录入：<text class="sc-tip-b">{{ scannerLabel }}</text></view>
                <view class="qa-actions">
                    <view class="qa-btn qa-btn--ghost" @tap="closeScanner">取消</view>
                </view>
            </view>
        </view>

        <!-- 分类选择弹窗 -->
        <view class="qa-mask" v-if="catModal" @tap="catModal = false">
            <view class="qa-popup" @tap.stop>
                <view class="qa-header">
                    <text class="qa-title">选择分类</text>
                    <text class="qa-close" @tap="catModal = false">×</text>
                </view>
                <view class="qa-list">
                    <view class="qa-opt" :class="{ 'qa-opt--sel': form.categoryId === c.id }" v-for="c in categoryOptions" :key="c.id" @tap="pickCategory(c)">
                        <text>{{ c.name }}</text>
                        <check-icon v-if="form.categoryId === c.id" class="qa-opt-ck" />
                    </view>
                    <view v-if="!categoryOptions.length" class="qa-empty">暂无分类数据，请先在分类管理中创建</view>
                </view>
            </view>
        </view>
    </view>
</template>

<script setup lang="ts">
import { computed, onBeforeUnmount, reactive, ref, watch } from 'vue'
import { FormModel } from '@/zxform/core/model'
import { buildFormView } from '@/zxform/renderer/view'
import { PRODUCT_ARCHIVE_DEFINITION } from '@/zxform/templates/product-archive'
import {
  listBrands,
  listUnits,
  productsApi,
  type BrandItem,
  type UnitItem,
} from '@/api/modules/products'
import { categoriesApi, type CategoryInfo } from '@/api/modules/categories'
import { formatBaseQuantity, normalizeBaseFactor } from '@zhixiang/calc'
import { businessSettingsState, formatPriceInput, formatPriceNumber } from '@/utils/business-settings'
import { PRODUCT_DETAIL_THUMB_COLORS } from '@/constants/colors'
import { SYSTEM_PRICE_TYPES, type SystemPriceKey } from '@/constants/price-types'

const props = defineProps<{
  model: FormModel
  editable: boolean
  imageUploadGate?: { enabled: boolean; hint: string }
  uploadImage?: (filePath: string) => Promise<string>
}>()

const emit = defineEmits<{
  (e: 'change', key?: string): void
  (e: 'need-edit'): void
}>()

const businessSettings = businessSettingsState
function fmtPrice(value: number | string | null | undefined): string {
  return formatPriceNumber(value as any, businessSettings)
}
function fmtPriceInput(value: number | string | null | undefined): string {
  return formatPriceInput(value as any, businessSettings)
}

const tick = ref(0)
const templateTag = computed(() => `${PRODUCT_ARCHIVE_DEFINITION.formKey}@${PRODUCT_ARCHIVE_DEFINITION.version}`)
const view = computed(() => {
  tick.value
  return buildFormView(props.model)
})
function hasSection(key: string): boolean {
  return view.value.sections.some((section) => section.key === key && section.fields.length > 0)
}
function hasField(key: string): boolean {
  return view.value.sections.some((section) => section.fields.some((field) => field.key === key))
}
function sectionTitle(key: string, fallback: string): string {
  return view.value.sections.find((section) => section.key === key)?.title || fallback
}
function fieldLabel(key: string, fallback: string): string {
  for (const section of view.value.sections) {
    const hit = section.fields.find((field) => field.key === key)
    if (hit) return hit.label
  }
  return fallback
}
const stockSectionTitle = computed(() => sectionTitle('stock', '库存信息'))
const stockQtyLabel = computed(() => fieldLabel('availableQty', '当前库存'))

// ── 本地编辑态（从 product.archive FormModel 注入；每次变更同步回 model） ──
const hydrating = ref(false)
const form = reactive({
  name: '',
  brandName: '',
  categoryId: 0,
  categoryName: '',
  unit: '',
  specs: '',
  origin: '',
  alcoholContent: '',
  barcode: '',
  saleChannels: [] as string[],
  status: 'ON_SALE',
  isNew: false,
  isRecommend: false,
  enabled: true,
  shelfLifeOn: true,
  batchOn: false,
  mainImage: '',
})
const skuName = ref('')
const spuCode = ref('')
const skuCode = ref('')
const boxBarcode = ref('')
const boxUnit = ref('')
const boxRatioText = ref('1')
const volume = ref('')
const packaging = ref('')
const temperature = ref('NORMAL')
const priceForm = reactive<Record<SystemPriceKey, string>>({
  costPrice: '',
  retailPrice: '',
  wholesalePrice: '',
  storePrice: '',
  miniappPrice: '',
})
const units = ref<any[]>([])
const stock = ref(0)
const warningThreshold = ref(0)
const traceEnabled = ref(false)
const tags = ref<string[]>([])
const tagInput = ref('')
const createdAt = ref('')
const updatedAt = ref('')
const dirtyKeys = reactive<Record<string, boolean>>({})

const editable = computed(() => props.editable)

function valueOf(key: string): any {
  return props.model?.getValue(key)
}
function toPriceFormValue(v: unknown): string {
  if (v === null || v === undefined || v === '') return ''
  const n = Number(v)
  return Number.isFinite(n) ? fmtPriceInput(n) : ''
}
function nullableNumber(value: unknown): number | null {
  if (value === null || value === undefined || value === '') return null
  const n = Number(value)
  return Number.isFinite(n) ? n : null
}
function numericOrZero(value: unknown): number {
  if (value === null || value === undefined || value === '') return 0
  const n = Number(value)
  return Number.isFinite(n) ? n : 0
}

function hydrateFromModel(): void {
  if (!props.model) return
  hydrating.value = true
  const v = props.model.values as Record<string, any>
  form.name = String(v.spuName ?? '')
  skuName.value = String(v.skuName ?? v.spuName ?? '')
  spuCode.value = String(v.spuCode ?? '')
  skuCode.value = String(v.skuCode ?? '')
  form.brandName = String(v.brandName ?? '')
  form.categoryId = Number(v.categoryId ?? 0) || 0
  form.categoryName = String(v.categoryName ?? '')
  // 主单位只读取档案 mainUnit 权威字段（来自商品主单位配置），不按单位数组位置推断
  form.unit = String(v.mainUnit ?? '')
  form.specs = String(v.specs ?? '')
  form.origin = String(v.origin ?? '')
  form.alcoholContent = String(v.alcoholContent ?? '')
  form.barcode = String(v.barcode ?? '')
  boxBarcode.value = String(v.boxBarcode ?? '')
  boxUnit.value = String(v.boxUnit ?? '')
  boxRatioText.value = String(v.boxRatio ?? 1)
  volume.value = String(v.volume ?? '')
  packaging.value = String(v.packaging ?? '')
  temperature.value = String(v.temperature ?? 'NORMAL')
  const statusRaw = v.spuStatus ?? v.status
  form.status = statusRaw === 'OFF_SALE' || statusRaw === 0 || statusRaw === 'OFF' ? 'OFF_SALE' : 'ON_SALE'
  form.isNew = Boolean(v.isNew)
  form.isRecommend = Boolean(v.isRecommend)
  form.enabled = v.enabled === undefined ? true : Boolean(v.enabled)
  form.shelfLifeOn = v.shelfLifeOn === undefined ? true : Boolean(v.shelfLifeOn)
  form.batchOn = Boolean(v.batchOn)
  form.mainImage = String(v.mainImage ?? '')
  form.saleChannels = Array.isArray(v.saleChannels) ? v.saleChannels.map((c: unknown) => String(c)) : []
  priceForm.costPrice = toPriceFormValue(v.costPrice)
  priceForm.retailPrice = toPriceFormValue(v.retailPrice)
  priceForm.wholesalePrice = toPriceFormValue(v.wholesalePrice)
  priceForm.miniappPrice = toPriceFormValue(v.miniappPrice)
  priceForm.storePrice = toPriceFormValue(v.storePrice)
  stock.value = numericOrZero(v.availableQty)
  warningThreshold.value = numericOrZero(v.warningThreshold)
  traceEnabled.value = Boolean(v.traceEnabled)
  tags.value = Array.isArray(v.marketingTags) ? v.marketingTags.map((t: unknown) => String(t)) : []
  createdAt.value = String(v.createdAt ?? '')
  updatedAt.value = String(v.updatedAt ?? '')

  const rawUnits: any[] = (Array.isArray(v.units) ? v.units : []).map((u: any) => {
    const factor = normalizeBaseFactor(u.baseFactor ?? u.ratio ?? 1)
    const tiers = (u.priceTiers || {}) as Record<string, unknown>
    return {
      ...u,
      id: u.id,
      unitName: String(u.unitName ?? u.name ?? ''),
      ratio: factor,
      barcode: u.barcode ?? '',
      retailPrice: u.retailPrice ?? tiers.retail ?? '',
      wholesalePrice: u.wholesalePrice ?? tiers.wholesale ?? '',
      storePrice: u.storePrice ?? tiers.store ?? '',
      miniappPrice: u.miniappPrice ?? tiers.miniapp ?? '',
      isBase: u.isBase === true || Number(u.isBase) === 1 ? 1 : 0,
      a: 1,
      b: 1,
    }
  })
  const baseIdx = rawUnits.findIndex((u) => Number(u.isBase) === 1)
  if (baseIdx > 0) rawUnits.unshift(rawUnits.splice(baseIdx, 1)[0])
  if (!rawUnits.some((u) => Number(u.isBase) === 1)) {
    rawUnits.unshift({
      id: 0,
      unitName: String(v.baseUnit ?? form.unit ?? ''),
      ratio: 1,
      barcode: v.barcode ?? '',
      retailPrice: priceForm.retailPrice,
      wholesalePrice: priceForm.wholesalePrice,
      storePrice: priceForm.storePrice,
      miniappPrice: priceForm.miniappPrice,
      isBase: 1,
      a: 1,
      b: 1,
    })
  }
  for (let i = 1; i < rawUnits.length; i++) {
    const prevFactor = normalizeBaseFactor(rawUnits[i - 1]?.ratio)
    const curFactor = normalizeBaseFactor(rawUnits[i]?.ratio)
    const prevInt = Math.round(prevFactor)
    const curInt = Math.round(curFactor)
    const isIntPair = Math.abs(prevFactor - prevInt) < 1e-6 && Math.abs(curFactor - curInt) < 1e-6 && prevInt > 0 && curInt > 0
    if (isIntPair) {
      let x = prevInt, y = curInt
      while (y) { const t = x % y; x = y; y = t }
      rawUnits[i].a = curInt / x
      rawUnits[i].b = prevInt / x
    } else {
      rawUnits[i].a = 1
      rawUnits[i].b = Math.round((prevFactor / curFactor) * 10000) / 10000
    }
  }
  units.value = rawUnits
  // 主单位标记按真实配置（form.unit）标记，不按数组位置
  for (const u of units.value) u.isMain = u.unitName === form.unit
  const upf: Record<number, Record<string, string>> = {}
  units.value.forEach((u, i) => {
    if (i > 0) {
      upf[i] = {
        retailPrice: u.retailPrice != null && u.retailPrice !== '' ? fmtPriceInput(u.retailPrice) : '',
        wholesalePrice: u.wholesalePrice != null && u.wholesalePrice !== '' ? fmtPriceInput(u.wholesalePrice) : '',
        miniappPrice: u.miniappPrice != null && u.miniappPrice !== '' ? fmtPriceInput(u.miniappPrice) : '',
        storePrice: u.storePrice != null && u.storePrice !== '' ? fmtPriceInput(u.storePrice) : '',
      }
    }
  })
  unitPriceForm.value = upf
  Object.keys(unitCostManual.value).forEach((k) => delete unitCostManual.value[Number(k)])
  removedUnitIds.value = []
  Object.keys(unitEdits).forEach((k) => delete unitEdits[Number(k)])
  Object.keys(unitPriceEdits).forEach((k) => delete unitPriceEdits[Number(k)])
  hydrating.value = false
  tick.value += 1
}

/** 把本地编辑态整体同步回 product.archive FormModel（模板字段为唯一记录结构） */
function commitAll(): void {
  if (hydrating.value || !props.model) return
  const baseRow = units.value.find((u) => Number(u.isBase) === 1) || units.value[0]
  const patch: Record<string, unknown> = {
    spuName: form.name,
    skuName: skuName.value || form.name,
    spuCode: spuCode.value,
    skuCode: skuCode.value,
    categoryId: Number(form.categoryId) || 0,
    categoryName: form.categoryName,
    brandName: form.brandName,
    origin: form.origin,
    specs: form.specs,
    alcoholContent: form.alcoholContent,
    mainImage: form.mainImage,
    mainUnit: form.unit,
    baseUnit: baseRow?.unitName || '',
    boxBarcode: boxBarcode.value,
    boxUnit: boxUnit.value,
    boxRatio: Number(boxRatioText.value) || 1,
    volume: volume.value,
    packaging: packaging.value,
    temperature: temperature.value,
    barcode: form.barcode,
    status: form.status,
    spuStatus: form.status,
    skuStatus: form.status === 'OFF_SALE' ? 0 : 1,
    enabled: Boolean(form.enabled),
    shelfLifeOn: Boolean(form.shelfLifeOn),
    batchOn: Boolean(form.batchOn),
    isNew: Boolean(form.isNew),
    isRecommend: Boolean(form.isRecommend),
    traceEnabled: Boolean(traceEnabled.value),
    saleChannels: [...form.saleChannels],
    marketingTags: [...tags.value],
    retailPrice: nullableNumber(priceForm.retailPrice),
    wholesalePrice: nullableNumber(priceForm.wholesalePrice),
    costPrice: nullableNumber(priceForm.costPrice),
    miniappPrice: nullableNumber(priceForm.miniappPrice),
    storePrice: nullableNumber(priceForm.storePrice),
    availableQty: numericOrZero(stock.value),
    warningThreshold: numericOrZero(warningThreshold.value),
    createdAt: createdAt.value,
    updatedAt: updatedAt.value,
    units: units.value.map((u) => ({
      id: u.id,
      name: u.unitName,
      baseFactor: Number(u.ratio) || 1,
      isBase: Number(u.isBase) === 1,
      isMain: u.unitName === form.unit,
      barcode: u.barcode || '',
      priceTiers: {
        retail: nullableNumber(u.retailPrice),
        wholesale: nullableNumber(u.wholesalePrice),
        miniapp: nullableNumber(u.miniappPrice),
        store: nullableNumber(u.storePrice),
      },
      sortNo: u.sortNo,
      status: u.status,
    })),
  }
  for (const [key, value] of Object.entries(patch)) props.model.setValue(key, value)
  tick.value += 1
  emit('change')
}

function markField(key: string): void {
  dirtyKeys[key] = true
  tick.value += 1
}
function needEdit(): void {
  emit('need-edit')
  uni.showToast({ title: '已保存状态不可修改，请点底部「修改」', icon: 'none' })
}

const THUMB_COLORS = PRODUCT_DETAIL_THUMB_COLORS
const thumbTint = computed(() => THUMB_COLORS[hashStr(form.name || '商') % THUMB_COLORS.length] + '1A')
const thumbColor = computed(() => THUMB_COLORS[hashStr(form.name || '商') % THUMB_COLORS.length])
function hashStr(s: string) {
  let h = 0
  for (let i = 0; i < s.length; i++) h = (h * 31 + s.charCodeAt(i)) >>> 0
  return h
}

// ---- 基础库/选择器 ----
const dropOpen = ref('')
const brandOptions = ref<BrandItem[]>([])
const unitOptions = ref<UnitItem[]>([])
const categoryOptions = ref<CategoryInfo[]>([])
const specOptions = ref<string[]>([])
const originOptions = ref<string[]>([])
const brandCustom = ref('')
const unitCustom = ref('')
const specCustom = ref('')
const originCustom = ref('')
const catModal = ref(false)
let brandsLoaded = false
let unitsLoaded = false
let catsLoaded = false
let libsLoaded = false

async function ensureBrands() {
  if (brandsLoaded) return
  brandsLoaded = true
  try { brandOptions.value = await listBrands() } catch { /* 可自定义输入 */ }
}
async function ensureUnits() {
  if (unitsLoaded) return
  unitsLoaded = true
  try { unitOptions.value = await listUnits() } catch { /* 可自定义输入 */ }
}
async function ensureCategories() {
  if (catsLoaded) return
  catsLoaded = true
  try { categoryOptions.value = await categoriesApi.list() } catch { /* 可自定义输入 */ }
}
async function ensureSpecOriginLibs() {
  if (libsLoaded) return
  libsLoaded = true
  try {
    const r = await productsApi.list({ page: 1, pageSize: 200 })
    const specs = new Set<string>()
    const origins = new Set<string>()
    for (const p of r.list) {
      if (p.specs && p.specs.trim()) specs.add(p.specs.trim())
      if (p.origin && p.origin.trim()) origins.add(p.origin.trim())
    }
    specOptions.value = [...specs]
    originOptions.value = [...origins]
  } catch { /* 可自定义输入 */ }
}
function toggleDrop(key: 'brand' | 'unit' | 'spec' | 'origin') {
  if (!editable.value) { needEdit(); return }
  if (dropOpen.value === key) { dropOpen.value = ''; return }
  dropOpen.value = key
  if (key === 'brand') ensureBrands()
  else if (key === 'unit') ensureUnits()
  else ensureSpecOriginLibs()
}
function pickBrand(name: string) {
  const v = (name || '').trim()
  if (!v) return
  form.brandName = v
  brandCustom.value = ''
  dropOpen.value = ''
  markField('brand')
}
function pickUnit(name: string) {
  const v = (name || '').trim()
  if (!v) return
  if (usedUnitNames.value.includes(v)) {
    uni.showToast({ title: `单位「${v}」已被辅单位使用`, icon: 'none' })
    return
  }
  if (form.unit === v) { dropOpen.value = ''; return }
  form.unit = v
  if (units.value.length === 1 && Number(units.value[0].isBase) === 1 && !units.value[0].id) {
    units.value[0].unitName = v
  }
  for (const u of units.value) u.isMain = u.unitName === v
  unitCustom.value = ''
  dropOpen.value = ''
  markField('unit')
}
function pickSpec(v: string) {
  const s = (v || '').trim()
  if (!s) return
  form.specs = s
  specCustom.value = ''
  dropOpen.value = ''
  markField('specs')
}
function pickOrigin(v: string) {
  const s = (v || '').trim()
  if (!s) return
  form.origin = s
  originCustom.value = ''
  dropOpen.value = ''
  markField('origin')
}
function openCatPicker() {
  if (!editable.value) { needEdit(); return }
  ensureCategories()
  catModal.value = true
}
function pickCategory(cat: CategoryInfo) {
  if (!cat?.name) return
  form.categoryName = cat.name
  form.categoryId = Number(cat.id) || 0
  catModal.value = false
  markField('category')
}

// ---- 价格 / 单位换算 ----
function onPriceFocus(key: string) {
  if (!editable.value) return
  if (String((priceForm as any)[key] ?? '') !== '0') (priceForm as any)[key] = '0'
}
function onPriceInput(key: string, e: any) {
  if (!editable.value) return
  (priceForm as any)[key] = e.detail.value || ''
  markField('price:' + key)
  if (key === 'costPrice') {
    Object.keys(unitCostManual.value).forEach((k) => delete unitCostManual.value[Number(k)])
    return
  }
  syncUnitPricesFrom(key, e.detail.value || '')
}
const UNIT_PRICE_KEYS = ['retailPrice', 'wholesalePrice', 'storePrice', 'miniappPrice']
function syncUnitPricesFrom(key: string, v: string) {
  if (!UNIT_PRICE_KEYS.includes(key)) return
  const base = parseFloat(v)
  if (!isFinite(base)) return
  for (let i = 1; i < units.value.length; i++) {
    const f = unitFactor(i)
    if (!f) continue
    const nv = fmtPriceInput(base / f)
    if (!unitPriceForm.value[i]) unitPriceForm.value[i] = {}
    unitPriceForm.value[i][key] = nv
    if (!unitPriceEdits[i]) unitPriceEdits[i] = {}
    unitPriceEdits[i][key] = nv
    markField(`unitPrice:${i}:${key}`)
  }
}
const priceRows = computed<Array<{ key: SystemPriceKey; label: string }>>(() =>
  SYSTEM_PRICE_TYPES.map(({ key, label }) => ({ key, label })),
)
const subUnits = computed(() => units.value.slice(1))
const baseUnitName = computed(() => {
  const base = units.value.find((u) => Number(u.isBase) === 1)
  return String(base?.unitName || valueOf('baseUnit') || '')
})
const priceUnits = computed(() => (
  units.value.length > 0
    ? units.value
    : [{ unitName: baseUnitName.value, isBase: 1 }]
))

const stockBadgeCls = computed(() => {
  if (stock.value <= 0) return 'pd-badge--out'
  if (warningThreshold.value > 0 && stock.value <= warningThreshold.value) return 'pd-badge--warn'
  return 'pd-badge--ok'
})
const stockBadgeTxt = computed(() => {
  if (stock.value <= 0) return '已缺货'
  if (warningThreshold.value > 0 && stock.value <= warningThreshold.value) return '库存预警'
  return '库存充足'
})
const stockBreakdown = computed(() => {
  const fallbackUnit = String(form.unit || baseUnitName.value || '')
  if (!units.value.length) return `${stock.value}${fallbackUnit}`
  const mainName = String(form.unit || units.value[0]?.unitName || fallbackUnit)
  if (!mainName) return String(stock.value)
  const text = formatBaseQuantity(stock.value, units.value as any, mainName)
  return text || `${stock.value}${fallbackUnit}`
})
const marginText = computed(() => {
  if (priceForm.costPrice === '' || priceForm.retailPrice === '') return '—'
  const cost = Number(priceForm.costPrice)
  const retail = Number(priceForm.retailPrice)
  if (!isFinite(cost) || !(retail > 0)) return '—'
  return `¥${fmtPrice(retail - cost)} · ${((retail - cost) / retail * 100).toFixed(1)}%`
})
const stockAmount = computed(() => {
  const cp = Number(priceForm.costPrice)
  if (!(cp > 0)) return '¥—'
  return '¥' + fmtPrice(stock.value * cp)
})
const chainText = computed(() => {
  if (units.value.length < 2) return ''
  const segs: string[] = []
  for (let i = 1; i < units.value.length; i++) {
    const { a, b } = unitAb(i)
    segs.push(`${a} ${units.value[i - 1]?.unitName || ''} = ${b} ${units.value[i]?.unitName || ''}`)
  }
  return segs.join('，')
})

// ---- 渠道 / 标记 / 开关 / 标签 ----
const channelOptions = [
  { label: '门店零售', value: 'STORE_RETAIL' },
  { label: '门店批发', value: 'STORE_WHOLESALE' },
  { label: '小程序零售', value: 'MINIAPP_RETAIL' },
  { label: '小程序批发', value: 'MINIAPP_WHOLESALE' },
  { label: '京东秒送', value: 'jd' },
  { label: '美团', value: 'mt' },
  { label: '饿了么', value: 'ele' },
]
function toggleChannel(v: string) {
  if (!editable.value) { needEdit(); return }
  const idx = form.saleChannels.indexOf(v)
  if (idx >= 0) form.saleChannels.splice(idx, 1)
  else form.saleChannels.push(v)
  markField('channels')
}
function setStatus(v: string) {
  if (!editable.value) { needEdit(); return }
  form.status = v
  markField('status')
}
function toggleNew() {
  if (!editable.value) { needEdit(); return }
  form.isNew = !form.isNew
  markField('isNew')
}
function toggleRecommend() {
  if (!editable.value) { needEdit(); return }
  form.isRecommend = !form.isRecommend
  markField('isRecommend')
}
function onWarningFocus() {
  if (!editable.value) return
  if (warningThreshold.value !== 0) warningThreshold.value = 0
}
function onWarningThreshold(e: any) {
  if (!editable.value) return
  const v = Number(e.detail.value)
  warningThreshold.value = isFinite(v) && v >= 0 ? v : 0
  markField('warningThreshold')
}
function toggleTrace() {
  if (!editable.value) { needEdit(); return }
  traceEnabled.value = !traceEnabled.value
  markField('traceEnabled')
}
function toggleEnabled() {
  if (!editable.value) { needEdit(); return }
  form.enabled = !form.enabled
  markField('enabled')
}
function toggleShelfLife() {
  if (!editable.value) { needEdit(); return }
  form.shelfLifeOn = !form.shelfLifeOn
  markField('shelfLifeOn')
}
function toggleBatch() {
  if (!editable.value) { needEdit(); return }
  form.batchOn = !form.batchOn
  markField('batchOn')
}
function toggleOnSale() {
  if (!editable.value) { needEdit(); return }
  form.status = form.status === 'ON_SALE' ? 'OFF_SALE' : 'ON_SALE'
  markField('status')
}
function addTag() {
  if (!editable.value) { needEdit(); return }
  const v = tagInput.value.trim()
  if (!v) return
  if (!tags.value.includes(v)) tags.value.push(v)
  tagInput.value = ''
  markField('tags')
}
function removeTag(i: number) {
  if (!editable.value) { needEdit(); return }
  tags.value.splice(i, 1)
  markField('tags')
}

// ---- 扫码录入 ----
const scanner = reactive({ open: false, type: 'base' as 'base' | 'unit', index: -1 })
let scanStream: MediaStream | null = null
let scanRaf = 0
const scannerLabel = computed(() =>
  scanner.type === 'unit' ? `辅单位「${units.value[scanner.index]?.unitName || ''}」条码` : '商品条码',
)
function openScanner(type: 'base' | 'unit', index = -1) {
  if (!editable.value) { needEdit(); return }
  let scanned = false
  // #ifdef APP-PLUS
  if (!scanned) {
    uni.scanCode({
      success: (res) => applyScanned(type, index, (res as any).result || ''),
      fail: () => {},
    })
    scanned = true
  }
  // #endif
  // #ifdef MP-WEIXIN
  if (!scanned) {
    uni.scanCode({
      success: (res) => applyScanned(type, index, (res as any).result || ''),
      fail: () => {},
    })
    scanned = true
  }
  // #endif
  // #ifdef H5
  if (scanned) return
  const supported = !!(navigator.mediaDevices && (navigator.mediaDevices as any).getUserMedia && 'BarcodeDetector' in window)
  if (!supported) {
    uni.showToast({ title: '当前设备暂不支持扫码，请手动输入', icon: 'none' })
    return
  }
  scanner.type = type
  scanner.index = index
  scanner.open = true
  setTimeout(startScan, 320)
  // #endif
}
// #ifdef H5
function scanVideoEl(): HTMLVideoElement | null {
  return (document.querySelector('#scVideo video') || document.getElementById('scVideo')) as HTMLVideoElement | null
}
async function startScan() {
  if (!scanner.open) return
  try {
    const stream = await navigator.mediaDevices.getUserMedia({
      video: { facingMode: { ideal: 'environment' }, width: { ideal: 1280 }, height: { ideal: 720 } },
    })
    if (!scanner.open) { stream.getTracks().forEach((t) => t.stop()); return }
    scanStream = stream
    const v = scanVideoEl()
    if (v) {
      (v as any).srcObject = stream
      const p = v.play()
      if (p && p.catch) p.catch(() => {})
    }
    let det: any
    try {
      det = new (window as any).BarcodeDetector({ formats: ['ean_13', 'ean_8', 'upc_a', 'upc_e', 'code_128', 'code_39', 'itf', 'codabar', 'qr_code'] })
    } catch {
      det = new (window as any).BarcodeDetector()
    }
    const loop = async () => {
      if (!scanner.open) return
      const el = scanVideoEl()
      if (!el || el.readyState < 2) { scanRaf = requestAnimationFrame(loop); return }
      try {
        const codes = await det.detect(el)
        if (codes && codes.length && codes[0].rawValue) {
          applyScanned(scanner.type, scanner.index, String(codes[0].rawValue))
          return
        }
      } catch { /* 单帧识别失败继续下一帧 */ }
      if (scanner.open) scanRaf = requestAnimationFrame(loop)
    }
    loop()
  } catch {
    uni.showToast({ title: '无法访问摄像头，请检查权限', icon: 'none' })
    closeScanner()
  }
}
// #endif
function stopScan() {
  // #ifdef H5
  if (scanRaf) { cancelAnimationFrame(scanRaf); scanRaf = 0 }
  if (scanStream) { scanStream.getTracks().forEach((t) => t.stop()); scanStream = null }
  const v = scanVideoEl()
  if (v && (v as any).srcObject) (v as any).srcObject = null
  // #endif
}
function closeScanner() {
  scanner.open = false
  stopScan()
}
function applyScanned(type: 'base' | 'unit', index: number, code: string) {
  closeScanner()
  const scanned = String(code || '').trim()
  if (!scanned) return
  if (type === 'unit') {
    const u = units.value[index]
    if (!u) return
    u.barcode = scanned
    unitEdits[index] = { ...(unitEdits[index] || {}), barcode: scanned }
    markField(`unit:${index}:barcode`)
    uni.showToast({ title: `已录入「${u.unitName || '辅单位'}」条码 ${scanned}`, icon: 'none' })
  } else {
    form.barcode = scanned
    markField('barcode')
    uni.showToast({ title: `已录入商品条码 ${scanned}`, icon: 'none' })
  }
}

// ---- 图片 ----
const imagePanelOpen = ref(false)
const imageLinkOpen = ref(false)
const imageLinkInput = ref('')
function onThumbTap() {
  if (!editable.value) { needEdit(); return }
  imagePanelOpen.value = !imagePanelOpen.value
}
function gateOrHint(g: { enabled: boolean; hint: string }): boolean {
  if (g.enabled) return true
  uni.showToast({ title: g.hint, icon: 'none' })
  return false
}
function pickImage(source: 'camera' | 'album') {
  if (props.imageUploadGate && !gateOrHint(props.imageUploadGate)) return
  uni.chooseImage({
    count: 1,
    sourceType: [source],
    success: async (res) => {
      const file = res.tempFilePaths?.[0]
      if (!file) return
      uni.showLoading({ title: '上传中...' })
      try {
        const url = props.uploadImage ? await props.uploadImage(file) : ''
        if (!url) throw new Error('图片上传通道不可用')
        form.mainImage = url
        markField('mainImage')
        uni.hideLoading()
        uni.showToast({ title: source === 'camera' ? '拍照完成，主图已更新' : '已设为主图', icon: 'none' })
      } catch (err: any) {
        uni.hideLoading()
        uni.showToast({ title: err?.message || '图片上传失败', icon: 'none' })
      }
    },
  })
}
function inputImageLink() {
  imageLinkInput.value = form.mainImage || ''
  imageLinkOpen.value = true
}
function applyImageLink() {
  const url = imageLinkInput.value.trim()
  if (!url) {
    uni.showToast({ title: '请输入图片链接', icon: 'none' })
    return
  }
  form.mainImage = url
  markField('mainImage')
  imageLinkOpen.value = false
  imagePanelOpen.value = false
}
function clearImage() {
  form.mainImage = ''
  markField('mainImage')
}

// ---- 单位链编辑 ----
const usedUnitNames = computed(() => {
  const names: string[] = []
  for (let i = 1; i < units.value.length; i++) {
    const n = (units.value[i]?.unitName || '').trim()
    if (n) names.push(n)
  }
  return names
})
const unitEdits = reactive<Record<number, { ratio?: number; barcode?: string }>>({})
const unitPriceEdits = reactive<Record<number, Record<string, string>>>({})
const unitPriceForm = ref<Record<number, Record<string, string>>>({})
const removedUnitIds = ref<number[]>([])
function unitAb(i: number): { a: number; b: number } {
  const u = units.value[i]
  if (!u) return { a: 1, b: 1 }
  const a = Number((u as any).a) > 0 ? Number((u as any).a) : 1
  const b = Number((u as any).b) > 0 ? Number((u as any).b) : 1
  return { a, b }
}
function abValue(i: number, side: 'a' | 'b'): string {
  const u = units.value[i] as any
  if (!u) return '1'
  const v = u[side]
  if (v !== undefined && v !== null && v !== '') return String(v)
  return side === 'a' ? '1' : String(Number(u.ratio) || 1)
}
function unitFactor(i: number): number {
  let f = 1
  for (let j = 1; j <= i; j++) {
    const { a, b } = unitAb(j)
    if (a > 0 && b > 0) f *= b / a
  }
  return f
}
function unitAbsoluteFactor(i: number): number {
  const rels = units.value.map((_, idx) => { const f = unitFactor(idx); return f > 0 ? f : 1 })
  const maxRel = rels.reduce((m, f) => Math.max(m, f), 1)
  const rel = rels[i] || 1
  const abs = maxRel / rel
  return Math.abs(abs - Math.round(abs)) < 1e-4 ? Math.round(abs) : Math.round(abs * 10000) / 10000
}
function recalcUnitRatios() {
  for (let j = 0; j < units.value.length; j++) {
    const u = units.value[j] as any
    const ratio = unitAbsoluteFactor(j)
    u.ratio = ratio
    if (u.id) unitEdits[j] = { ...(unitEdits[j] || {}), ratio }
  }
}
function onSubRatioFocus(i: number, side: 'a' | 'b') {
  if (!editable.value) return
  const u = units.value[i] as any
  if (!u) return
  if (String(u[side] ?? '') !== '0') u[side] = '0'
}
function onSubRatio(i: number, side: 'a' | 'b', e: any) {
  if (!editable.value) return
  const u = units.value[i] as any
  if (!u) return
  const raw = e?.detail?.value ?? ''
  const n = Number(raw)
  u[side] = raw === '' || !isFinite(n) ? '' : String(n)
  recalcUnitRatios()
  markField(`unit:${i}:ratio`)
  Object.keys(unitCostManual.value).forEach((k) => delete unitCostManual.value[Number(k)])
  for (let j = 1; j < units.value.length; j++) {
    const f = unitFactor(j)
    if (!f) continue
    UNIT_PRICE_KEYS.forEach((k) => {
      const base = Number(priceForm[k as keyof typeof priceForm])
      if (priceForm[k as keyof typeof priceForm] === '' || !isFinite(base)) return
      const nv = fmtPriceInput(base / f)
      if (!unitPriceForm.value[j]) unitPriceForm.value[j] = {}
      unitPriceForm.value[j][k] = nv
      if (!unitPriceEdits[j]) unitPriceEdits[j] = {}
      unitPriceEdits[j][k] = nv
      markField(`unitPrice:${j}:${k}`)
    })
  }
}
function onSubRatioBlur(i: number, side: 'a' | 'b', e: any) {
  const dom = e?.detail?.value ?? (e?.target as HTMLInputElement | undefined)?.value
  if (dom == null) return
  if (String(dom) !== abValue(i, side)) onSubRatio(i, side, { detail: { value: String(dom) } })
}
function onUnitBarcode(i: number, e: any) {
  if (!editable.value) return
  const u = units.value[i]
  if (!u) return
  u.barcode = e.detail.value || ''
  unitEdits[i] = { ...(unitEdits[i] || {}), barcode: u.barcode }
  markField(`unit:${i}:barcode`)
}
const unitCostManual = ref<Record<number, string>>({})
function unitCellDisplay(si: number, key: string): string {
  if (key === 'costPrice') {
    const m = unitCostManual.value[si + 1]
    if (m !== undefined && m !== '') {
      const mv = parseFloat(m)
      if (isFinite(mv)) return String(mv)
    }
    const base = parseFloat(priceForm.costPrice)
    const f = unitFactor(si + 1)
    if (!isFinite(base) || !f) return ''
    return fmtPriceInput(base / f)
  }
  return unitPriceForm.value[si + 1]?.[key] ?? ''
}
function onUnitCellFocus(si: number, key: string) {
  if (!editable.value) return
  if (key === 'costPrice') {
    unitCostManual.value[si + 1] = '0'
    return
  }
  const i = si + 1
  if (!unitPriceForm.value[i]) unitPriceForm.value[i] = {}
  if (String(unitPriceForm.value[i][key] ?? '') !== '0') unitPriceForm.value[i][key] = '0'
}
function onUnitCellInput(si: number, key: string, e: any) {
  if (key === 'costPrice') onUnitCostInput(si, e)
  else onUnitPrice(si + 1, key, e)
}
function onUnitCostInput(si: number, e: any) {
  if (!editable.value) return
  const i = si + 1
  const v = e?.detail?.value ?? ''
  unitCostManual.value[i] = v
  const val = parseFloat(v)
  if (!isFinite(val)) return
  const f = unitFactor(i) || 1
  ;(priceForm as any).costPrice = fmtPriceInput(val * f)
  markField('price:costPrice')
  Object.keys(unitCostManual.value).forEach((k) => {
    if (Number(k) !== i) delete unitCostManual.value[Number(k)]
  })
}
function onUnitPrice(i: number, key: string, e: any) {
  if (!editable.value) return
  const v = e.detail.value || ''
  if (!unitPriceForm.value[i]) unitPriceForm.value[i] = {}
  unitPriceForm.value[i][key] = v
  if (!unitPriceEdits[i]) unitPriceEdits[i] = {}
  unitPriceEdits[i][key] = v
  markField(`unitPrice:${i}:${key}`)
  const val = parseFloat(v)
  if (!isFinite(val)) return
  const fEdit = unitFactor(i) || 1
  const base = Math.round((val * fEdit) * 100) / 100
  priceForm[key as keyof typeof priceForm] = fmtPriceInput(base)
  markField('price:' + key)
  if (key === 'costPrice') return
  for (let j = 1; j < units.value.length; j++) {
    if (j === i) continue
    const f = unitFactor(j)
    if (!f) continue
    const nv = fmtPriceInput(base / f)
    if (!unitPriceForm.value[j]) unitPriceForm.value[j] = {}
    unitPriceForm.value[j][key] = nv
    if (!unitPriceEdits[j]) unitPriceEdits[j] = {}
    unitPriceEdits[j][key] = nv
    markField(`unitPrice:${j}:${key}`)
  }
}
const unitPicker = ref(false)
const unitKw = ref('')
const unitCustomName = ref('')
const unitLibFiltered = computed(() => {
  const kw = unitKw.value.trim().toLowerCase()
  const lib = unitOptions.value.map((u) => u.name)
  if (!kw) return lib
  return lib.filter((n) => n.toLowerCase().includes(kw))
})
function openUnitAddPicker() {
  if (!editable.value) { needEdit(); return }
  ensureUnits()
  if (units.value.length === 0) {
    units.value.push({ id: 0, unitName: baseUnitName.value, ratio: 1, barcode: '', isBase: 1, a: 1, b: 1 } as any)
  }
  unitKw.value = ''
  unitCustomName.value = ''
  unitPicker.value = true
}
function addUnitByName(name: string) {
  const nm = (name || '').trim()
  if (!nm) return
  if (units.value.some((u) => (u.unitName || '').trim() === nm)) {
    uni.showToast({ title: `单位「${nm}」已存在`, icon: 'none' })
    return
  }
  if (!editable.value) { needEdit(); return }
  const idx = units.value.length
  const prevFactor = unitFactor(idx - 1)
  const pf: Record<string, string> = {}
  UNIT_PRICE_KEYS.forEach((k) => {
    const base = Number(priceForm[k as keyof typeof priceForm])
    pf[k] = isFinite(base) && prevFactor ? fmtPriceInput(base / prevFactor) : ''
  })
  units.value.push({ id: 0, unitName: nm, ratio: 1, barcode: '', isBase: 0, a: 1, b: 1 } as any)
  recalcUnitRatios()
  unitPriceForm.value[idx] = pf
  markField(`unit:add:${idx}`)
  unitPicker.value = false
  uni.showToast({ title: `已添加辅单位「${nm}」，价格已按换算率自动填充`, icon: 'none' })
}
function addUnitCustom() {
  const v = unitCustomName.value.trim()
  if (!v) { uni.showToast({ title: '请输入单位名称', icon: 'none' }); return }
  addUnitByName(v)
}
function removeUnit(i: number) {
  if (!editable.value) { needEdit(); return }
  const u = units.value[i] as any
  if (!u || i === 0) return
  if (units.value.length <= 1) { uni.showToast({ title: '至少保留一个单位', icon: 'none' }); return }
  if (u.id) removedUnitIds.value.push(Number(u.id))
  const removedAb = unitAb(i)
  const nextOrig = units.value[i + 1] as any
  const nab = nextOrig ? unitAb(i + 1) : null
  units.value.splice(i, 1)
  const next = units.value[i] as any
  if (next && nab) {
    const ra = removedAb.a * nab.a
    const rb = removedAb.b * nab.b
    const ria = Math.round(ra), rib = Math.round(rb)
    if (Math.abs(ra - ria) < 1e-6 && Math.abs(rb - rib) < 1e-6 && ria > 0 && rib > 0) {
      let x = ria, y = rib
      while (y) { const t = x % y; x = y; y = t }
      next.a = ria / x
      next.b = rib / x
    } else {
      next.a = ra
      next.b = rb
    }
    recalcUnitRatios()
    markField(`unit:${i}:ratio`)
  }
  markField(`unit:del:${u.id || u.unitName || 'x'}`)
  reindexAfterRemove(i)
  uni.showToast({ title: `已删除辅单位「${u.unitName}」，保存后生效`, icon: 'none' })
}
function reindexAfterRemove(removedIdx: number) {
  const move = (src: Record<number, any>): Record<number, any> => {
    const out: Record<number, any> = {}
    Object.keys(src).forEach((k) => {
      const ki = Number(k)
      if (ki === removedIdx) return
      out[ki > removedIdx ? ki - 1 : ki] = src[ki]
    })
    return out
  }
  const ne = move({ ...unitEdits })
  Object.keys(unitEdits).forEach((k) => delete unitEdits[Number(k)])
  Object.assign(unitEdits, ne)
  const pe = move({ ...unitPriceEdits })
  Object.keys(unitPriceEdits).forEach((k) => delete unitPriceEdits[Number(k)])
  Object.assign(unitPriceEdits, pe)
  unitPriceForm.value = move(unitPriceForm.value)
  unitCostManual.value = move(unitCostManual.value)
}

watch(() => props.model, hydrateFromModel)
hydrateFromModel()
watch(
  [form, units, priceForm, tags, stock, warningThreshold, traceEnabled, skuName, spuCode, skuCode, boxBarcode, boxUnit, boxRatioText, volume, packaging, temperature, createdAt, updatedAt],
  () => commitAll(),
  { deep: true, flush: 'sync' },
)

onBeforeUnmount(() => closeScanner())
</script>

<style lang="scss" scoped>
@import './product-detail.scss';
</style>
