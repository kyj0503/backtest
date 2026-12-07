import json, statistics
with open('/reports/go.json') as source:
    report = json.load(source)
def pct(v, p):
    v = sorted(v); k = (len(v) - 1) * p; f = int(k)
    return v[f] + (v[min(f + 1, len(v) - 1)] - v[f]) * (k - f)
def med(rep, n):
    c = [c for c in rep['cases'] if c['name'] == n][0]
    return statistics.median(x['ms'] for x in c['responses'])
responses = [item for case in report['cases'] for item in case['responses']]
print('requests', len(responses), 'ok', sum(item['status'] == 200 for item in responses))
timings = [item['ms'] for case in report['cases'] if case['concurrency'] == 1 for item in case['responses']]
print(f"go median={statistics.median(timings):.2f} p95={pct(timings,.95):.2f} "
      f"peak={report['end']['kernel_peak']/2**20:.2f}MiB idle={report['idle']['current']/2**20:.2f}MiB "
      f"events={report['memory_events'].split()}")
labels = {'usd_single': 'AAPL 단일 종목', 'usd_five_8years': '미국 5종목·8년', 'dca_monthly_1': '매월 적립·5년',
          'rebalance_monthly_1': '매월 리밸런싱·5년', 'sma_default': 'SMA 전략·5년', 'concurrent_16': '동시 16건'}
for name, label in labels.items():
    print(f"{label}\t{med(report, name):.2f} ms")
