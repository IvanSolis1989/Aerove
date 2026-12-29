// Release details and bilingual copy for the static page generator.
globalThis.AeroveSite = (() => {
  'use strict';
  const releaseBase = 'https://github.com/IvanSolis1989/Aerove/releases';
  const releaseTag = 'concord-v0.2.0';
  const RELEASE = {
    releaseVersion: '0.2.0',
    releaseApkUrl: `${releaseBase}/download/${releaseTag}/AEROVE-Concord-0.2.0-android-arm64.apk`,
    releaseChecksumsUrl: `${releaseBase}/download/${releaseTag}/AEROVE-Concord-0.2.0-SHA256SUMS`,
    releaseNotesUrl: `${releaseBase}/tag/${releaseTag}`,
  };

  const STRINGS = {
    en: {
      pageTitle: 'AEROVE — See your connection. Make it yours.',
      description: 'AEROVE is an open-source proxy client based on FlClash, with the Concord core and the AEROVE interface.',
      skip: 'Skip to content', navigation: 'Page sections', download: 'Download', start: 'Get started', docs: 'Docs',
      language: '中文', languageLabel: '切换到中文', themeLabel: 'Toggle dark theme',
      intro: 'An independent, open-source proxy client', heroTitle: 'See your connection.\nMake it yours.',
      heroDescription: 'AEROVE combines the original FlClash client with the Concord core and a dashboard you can arrange around how you connect.',
      exploreDocs: 'Explore the docs', overview: 'About AEROVE',
      feature1: 'A clear view', feature1Text: 'See connection status and traffic at a glance with layered cards and an editable dashboard.',
      feature2: 'Your network, your rules', feature2Text: 'Use profiles, proxy groups and rule-based routing to control where traffic goes.',
      feature3: 'Powered by Concord', feature3Text: 'Concord, a proxy core written in Rust, runs the connection.',
      releaseStatus: 'Download AEROVE',
      releasePlatform: 'Android ARM64 release',
      releaseMigration: 'Installs separately from earlier versions. Manually import your configuration file or subscription link.',
      releaseValidation: 'Physical-device testing and the complete Android visual review are still pending.',
      releaseApkLabel: 'Download Android ARM64 APK',
      releaseChecksumsLabel: 'SHA-256 checksums', releaseNotesLabel: 'Release notes',
      startTitle: 'From install to connected.', startLead: 'Use your own proxy configuration or subscription.',
      step1: 'Download and install', step1Text: 'Verify the Android ARM64 APK against the SHA-256 checksums before installing it.',
      step2: 'Import a profile', step2Text: 'Open Profiles and import a configuration file or a subscription link.',
      step3: 'Choose an outbound and connect', step3Text: 'Select a profile, node and outbound mode. On Android, allow the VPN request when connecting for the first time.',
      docsTitle: 'Documentation', docsIndex: 'All documentation',
      doc1: 'Using AEROVE', doc1Text: 'Configuration, profiles and routing.',
      doc2: 'Build from source', doc2Text: 'Toolchain requirements and build commands.', buildGuide: 'README.md',
      doc3: 'Contribute', doc3Text: 'Workspace structure, development workflow and verification.',
      communityTitle: 'Stay in the conversation.',
      communityText: 'Include your version or commit, operating system and steps to reproduce. Remove private data from logs and configurations.',
      channel: 'Telegram channel', group: 'Discussion group', issues: 'Report an issue',
      attribution: 'Thanks to the FlClash, Concord and Prism UI contributors.',
      footerLinks: 'Project links', acknowledgements: 'Sources & acknowledgements',
    },
    zh: {
      pageTitle: 'AEROVE — 看清连接，自在掌控。',
      description: 'AEROVE 是基于原版 FlClash 的开源代理客户端，采用 Concord 内核和 AEROVE 界面。',
      skip: '跳到正文', navigation: '页面导航', download: '下载', start: '开始使用', docs: '文档',
      language: 'EN', languageLabel: 'Switch to English', themeLabel: '切换深色主题',
      intro: '独立维护的开源代理客户端', heroTitle: '看清连接，\n自在掌控。',
      heroDescription: 'AEROVE 基于原版 FlClash，采用 Concord 内核，并提供可按使用习惯调整的仪表盘。',
      exploreDocs: '浏览文档', overview: '认识 AEROVE',
      feature1: '状态一目了然', feature1Text: '在可编辑的分层卡片中查看连接状态和流量。',
      feature2: '按自己的规则连接', feature2Text: '通过配置、代理组和规则分流决定流量的去向。',
      feature3: 'Concord 内核', feature3Text: '由 Rust 编写的 Concord 负责处理代理连接。',
      releaseStatus: '下载 AEROVE',
      releasePlatform: 'Android ARM64 正式版',
      releaseMigration: '与旧版独立安装，需手动导入配置或订阅。',
      releaseValidation: '真机测试与完整的 Android 视觉验收仍待完成。',
      releaseApkLabel: '下载 Android ARM64 APK',
      releaseChecksumsLabel: 'SHA-256 校验清单', releaseNotesLabel: '发行说明',
      startTitle: '从安装到连接。', startLead: '请准备自己的代理配置或订阅。',
      step1: '下载并安装', step1Text: '安装前，请用 SHA-256 清单核对 Android ARM64 安装包。',
      step2: '导入配置', step2Text: '打开配置页面，导入配置文件或订阅链接。',
      step3: '选择出口并连接', step3Text: '选择配置、节点与出站模式后启动连接。Android 首次连接时，按系统提示授权 VPN。',
      docsTitle: '使用文档', docsIndex: '完整文档导航',
      doc1: '使用 AEROVE', doc1Text: '了解配置导入、代理组和规则分流。',
      doc2: '从源码构建', doc2Text: '查看工具链要求和构建命令。', buildGuide: 'README_zh_CN.md',
      doc3: '参与开发', doc3Text: '了解仓库结构、开发流程和验证要求。',
      communityTitle: '一起交流，持续改进。',
      communityText: '反馈问题时，请附版本号或提交 SHA、操作系统和复现步骤。日志和配置请先脱敏。',
      channel: 'Telegram 频道', group: 'Telegram 交流群', issues: '提交问题或建议',
      attribution: '感谢 FlClash、Concord 和 Prism UI 的贡献者。',
      footerLinks: '项目链接', acknowledgements: '来源与鸣谢',
    },
  };
  const escapeHtml = value => String(value).replace(/[&<>"']/g, c => ({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
  return { RELEASE, STRINGS, escapeHtml };
})();
