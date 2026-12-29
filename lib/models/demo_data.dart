/// 脱敏假数据，仅供 UI 切片与 Android 同状态并排对照。
/// 界面必须明示「演示数据」，延迟等数值不得当作实测展示。
class DemoNode {
  const DemoNode({
    required this.id,
    required this.name,
    required this.group,
    required this.protocol,
    required this.demoLatencyMs,
    this.region = '未知',
  });

  final String id;
  final String name;
  final String group;
  final String protocol;

  /// 演示用延迟，null 表示测不到，界面显示「未知」。
  final int? demoLatencyMs;

  /// 地区（筛选面板地区多选用，演示值）。
  final String region;
}

const demoGroups = ['全部', '演示分组甲', '演示分组乙'];

const demoNodes = [
  DemoNode(
    id: 'demo-1',
    name: '演示节点 01',
    group: '演示分组甲',
    protocol: 'VLESS',
    demoLatencyMs: 86,
    region: '香港',
  ),
  DemoNode(
    id: 'demo-2',
    name: '演示节点 02',
    group: '演示分组甲',
    protocol: 'AnyTLS',
    demoLatencyMs: 142,
    region: '日本',
  ),
  DemoNode(
    id: 'demo-3',
    name: '演示节点 03',
    group: '演示分组乙',
    protocol: 'TUIC',
    demoLatencyMs: null,
    region: '新加坡',
  ),
  DemoNode(
    id: 'demo-4',
    name: '演示节点 04（链式）',
    group: '演示分组乙',
    protocol: 'SOCKS5 落地',
    demoLatencyMs: 210,
    region: '美国',
  ),
];
