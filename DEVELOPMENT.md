# Development Notes

이 문서는 AWS Amplify App Circuit Breaker 모듈 개발 과정에서 직면한 문제들과 해결 방안을 기록합니다.

## 📋 목차

1. [해결한 주요 문제들](#해결한-주요-문제들)
2. [기술적 결정 사항](#기술적-결정-사항)
3. [향후 개선 사항](#향후-개선-사항)

---

## 해결한 주요 문제들

### 1. 리소스 이름 중복 문제

**문제:**
같은 AWS 계정에서 이 모듈을 여러 번 사용할 경우, 리소스 이름이 충돌할 수 있습니다.

**고려한 해결책:**

1. **App ID를 이름에 포함**
   ```hcl
   alarm_name = "${var.amplify_app_name}-${var.amplify_app_id}-cost-alarm"
   ```
   - 장점: Amplify App ID는 AWS가 생성하므로 고유성 100% 보장
   - 단점: 리소스 이름이 길어짐

2. **고유한 prefix 변수 추가**
   ```hcl
   variable "resource_prefix" {
     description = "Unique prefix for all resources"
     type        = string
   }
   ```
   - 장점: 사용자가 고유한 prefix 지정 가능
   - 단점: 추가 변수 관리 필요

3. **문서화만 진행** (현재 방식)
   - 장점: 단순함, 추가 복잡도 없음
   - 단점: 사용자가 고유한 이름을 사용해야 함

**최종 결정:**
`amplify_app_name`만 사용하고 README에 명시

**이유:**
- 단순성 유지
- 대부분의 사용자는 각 Amplify 앱마다 고유한 이름을 사용함
- 필요시 사용자가 직접 고유한 이름을 지정할 수 있음

**문서화:**
```markdown
⚠️ 같은 AWS 계정에서 여러 번 사용 시 각 인스턴스마다 고유한 amplify_app_name을 사용하세요.
```

---

### 2. 비용 추적 방식 선택: CloudWatch vs AWS Budgets

**문제:**
비용 임계값 모니터링을 위한 서비스 선택

**비교 분석:**

| 기능 | CloudWatch Billing Alarms | AWS Budgets |
|------|---------------------------|-------------|
| **비용** | 무료 (10개 알람) | 처음 2개 무료, 이후 $0.60/월 |
| **예측 기능** | ❌ 없음 | ✅ 예상 비용 모니터링 |
| **필터링** | 서비스별 | 서비스, 태그, 리전, 계정 |
| **복잡도** | 낮음 | 중간-높음 |
| **SNS 통합** | ✅ 간단 | ✅ 가능 |
| **Budget Actions** | ❌ 없음 | ✅ 자동화 가능 |

**최종 결정:**
CloudWatch Billing Alarms

**이유:**
1. **단순성**: Terraform 리소스 3개로 구현 가능
2. **비용 효율**: 완전 무료
3. **충분한 기능**: 실시간 비용 모니터링만으로 충분
4. **빠른 응답**: 실시간 알림
5. **학습 곡선**: 낮음

**향후 확장:**
- README에 AWS Budgets 대안 섹션 추가
- 사용자가 선택할 수 있도록 가이드 제공

---

### 3. Cross-Region 지원

**문제:**
IAM Policy가 `data.aws_region.current.name`로 리전을 하드코딩하여, Circuit Breaker와 Amplify 앱이 다른 리전에 있을 경우 작동하지 않음.

**분석:**

```hcl
# 문제가 있는 코드
Resource = "arn:aws:amplify:${data.aws_region.current.name}:..."
#                            ^^^^^^^^^^^^^^^^^^^^^^^^^^^
#                            Terraform 실행 리전 (us-east-1)
```

**시나리오:**
- Circuit Breaker: `us-east-1` (Billing Alarms는 us-east-1 필수)
- Amplify App: `ap-northeast-2` (서울)
- 결과: Lambda가 서울의 Amplify 앱에 접근 불가 ❌

**해결책:**
`amplify_app_region` 변수 추가

```hcl
variable "amplify_app_region" {
  description = "AWS region where the Amplify app is deployed"
  type        = string
  default     = "us-east-1"
}

# IAM Policy
Resource = "arn:aws:amplify:${var.amplify_app_region}:..."
```

**아키텍처:**
```
us-east-1                     ap-northeast-2
┌──────────────────┐         ┌──────────────────┐
│ CloudWatch Alarm │         │                  │
│ SNS Topic        │         │                  │
│ Lambda ──────────┼────────→│ Amplify App      │
│ (Cross-region)   │         │   └─ Branches    │
└──────────────────┘         └──────────────────┘
```

**장점:**
- ✅ Amplify 앱을 원하는 리전에 배포 가능
- ✅ Circuit Breaker는 us-east-1 고정 (Billing 요구사항)
- ✅ 기존 사용자 영향 없음 (default: us-east-1)

**단점:**
- ⚠️ Cross-region Lambda 호출 (약간의 레이턴시)
- ⚠️ 추가 변수 관리

---

### 4. Amplify 앱별 비용 구분

**문제:**
CloudWatch Billing Metrics는 AWS 계정 전체의 Amplify 서비스 비용만 추적하며, 특정 Amplify 앱만의 비용을 구별할 수 없습니다.

**현재 구현:**
```hcl
dimensions = {
  ServiceName = "AWS Amplify"  # 모든 Amplify 앱 비용 합산
  Currency    = "USD"
}
```

**대안들:**

1. **Cost Explorer API + 태그**
   ```python
   ce_client.get_cost_and_usage(
       Filter={'Tags': {'Key': 'amplify:appId', 'Values': ['d1234567']}}
   )
   ```
   - 장점: 정확한 앱별 비용 추적
   - 단점: 복잡한 구현, Amplify 자동 태그 제한, 추가 Lambda 로직

2. **AWS Budgets + 태그**
   ```hcl
   cost_filters = {
     TagKeyValue = ["amplify:appId$d1234567"]
   }
   ```
   - 장점: 앱별 예산 설정 가능
   - 단점: 비용 발생 ($0.60/월), 태그 활성화 24시간 대기

3. **현재 방식 유지** (선택)
   - 장점: 단순함, 무료
   - 단점: 앱별 구분 불가

**최종 결정:**
현재 방식 유지, README에 한계 명시

**이유:**
- 대부분 사용자는 단일 Amplify 앱 운영
- 여러 앱이 있어도 전체 Amplify 비용 관리로 충분
- 복잡도 대비 실용성 낮음

**문서화:**
```markdown
## 비용 추적 제한사항

현재 구현은 **AWS 계정 전체의 Amplify 서비스 비용**을 추적합니다.

- 장점: 간단하고 안정적
- 단점: 특정 앱만의 비용 구별 불가

더 정확한 추적이 필요하다면 Cost Explorer API 사용을 고려하세요.
```

---

### 5. Output 최적화

**문제:**
초기에 13개의 output을 정의했지만, 실제로 사용되는 것은 4-5개뿐이었습니다.

**분석:**

| Output | 사용 빈도 | 결정 |
|--------|-----------|------|
| `cloudwatch_alarm_name` | ⭐⭐⭐ 높음 | ✅ 유지 |
| `cloudwatch_alarm_arn` | ⭐ 낮음 | ❌ 제거 |
| `sns_topic_arn` | ⭐⭐⭐ 높음 | ✅ 유지 |
| `sns_topic_name` | ⭐ 낮음 | ❌ 제거 |
| `lambda_function_name` | ⭐⭐⭐ 높음 | ✅ 유지 |
| `lambda_function_arn` | ⭐ 낮음 | ❌ 제거 |
| `lambda_log_group_name` | ⭐⭐⭐ 높음 | ✅ 유지 |
| `lambda_role_arn` | ⭐ 낮음 | ❌ 제거 |
| `lambda_role_name` | ⭐ 낮음 | ❌ 제거 |
| `amplify_app_id` | ⭐ 낮음 (입력값) | ❌ 제거 |
| `monitored_branch_names` | ⭐ 낮음 (입력값) | ❌ 제거 |
| `cost_threshold` | ⭐ 낮음 (입력값) | ❌ 제거 |
| `alarm_enabled` | ⭐ 낮음 (입력값) | ❌ 제거 |

**최종 결정:**
4개만 유지

**유지하는 Outputs의 실제 사용 사례:**

1. **cloudwatch_alarm_name** - 테스트
   ```bash
   aws cloudwatch set-alarm-state \
     --alarm-name $(terraform output -raw cloudwatch_alarm_name) \
     --state-value ALARM
   ```

2. **sns_topic_arn** - 이메일 알림 추가
   ```bash
   aws sns subscribe \
     --topic-arn $(terraform output -raw sns_topic_arn) \
     --protocol email \
     --notification-endpoint admin@example.com
   ```

3. **lambda_function_name** - 직접 테스트
   ```bash
   aws lambda invoke \
     --function-name $(terraform output -raw lambda_function_name) \
     --payload file://test.json response.json
   ```

4. **lambda_log_group_name** - 로그 조회
   ```bash
   aws logs tail $(terraform output -raw lambda_log_group_name) --follow
   ```

---

### 6. 테스트 전략

**문제:**
실제 브랜치를 삭제하지 않고 안전하게 테스트하는 방법이 필요했습니다.

**해결책:**
3단계 테스트 전략

**1단계: 로컬 Dry-run 테스트**
```python
# tests/test-lambda-local.py
def mock_amplify_client():
    mock_client = MagicMock()
    mock_client.delete_branch = lambda **kwargs: {
        'branch': {'branchArn': 'mock-arn'}
    }
    return mock_client
```
- ✅ 실제 AWS 리소스에 영향 없음
- ✅ Lambda 로직 검증
- ✅ 빠른 반복 테스트

**2단계: Lambda 직접 호출 테스트**
```bash
aws lambda invoke \
  --function-name <name> \
  --payload file://test-event.json \
  response.json
```
- ⚠️ 실제 브랜치가 있으면 삭제됨
- ✅ 전체 Lambda 함수 검증
- ✅ IAM 권한 검증

**3단계: Alarm 트리거 테스트**
```bash
./tests/test-alarm-trigger.sh <alarm-name>
```
- ⚠️ 실제 워크플로우 실행
- ✅ End-to-end 검증
- ✅ Production 배포 전 최종 확인

**구현한 테스트 도구:**
- `tests/test-lambda-local.py` - Dry-run 테스트
- `tests/test-alarm-trigger.sh` - Alarm 트리거
- `tests/lambda-test-event.json` - 테스트 이벤트
- `tests/README.md` - 상세 가이드

---

## 기술적 결정 사항

### Terraform 버전

```hcl
terraform {
  required_version = ">= 1.0"

  required_providers {
    aws     = { version = ">= 5.0" }
    archive = { version = ">= 2.0" }
  }
}
```

**이유:**
- Terraform 1.0+: 안정적인 API
- AWS Provider 5.0+: 최신 AWS 서비스 지원
- Archive Provider: Lambda 함수 패키징

### Lambda Runtime

**선택:** Python 3.12

**이유:**
1. **boto3 내장**: AWS SDK 기본 포함
2. **간단한 문법**: 읽기 쉬운 코드
3. **풍부한 에코시스템**: 많은 라이브러리
4. **AWS 지원**: 장기 지원 버전

**대안:**
- Node.js: 비동기 처리 우수하지만 이 프로젝트에는 불필요
- Go: 성능 우수하지만 복잡도 증가

### 보안 원칙

**최소 권한 (Least Privilege)**

```hcl
# ✅ 좋은 예: 특정 앱만
Resource = "arn:aws:amplify:*:*:apps/${var.amplify_app_id}/branches/*"

# ❌ 나쁜 예: 모든 앱
Resource = "arn:aws:amplify:*:*:apps/*/branches/*"
```

**적용:**
- Lambda는 특정 Amplify 앱의 브랜치만 삭제 가능
- CloudWatch Logs 쓰기 권한만 부여
- SNS는 특정 토픽에만 게시 가능

### 에러 처리

**Lambda 함수에서 구현한 에러 처리:**

1. **브랜치가 없을 때**
   ```python
   except ClientError as e:
       if e.response['Error']['Code'] == 'NotFoundException':
           results.append({'status': 'skipped', 'reason': 'Branch does not exist'})
   ```

2. **권한 오류**
   ```python
   except ClientError as e:
       if e.response['Error']['Code'] == 'AccessDenied':
           results.append({'status': 'failed', 'error': 'Permission denied'})
   ```

3. **알람 상태 확인**
   ```python
   if sns_message.get('NewStateValue') != 'ALARM':
       return {'statusCode': 200, 'body': 'Alarm not in ALARM state'}
   ```

**원칙:**
- 모든 예외 상황 처리
- 상세한 로그 기록
- Graceful degradation (부분 실패 허용)

---

## 향후 개선 사항

### 단기 (1-3개월)

- [ ] **SNS 이메일 알림**
  - 브랜치 삭제 시 관리자에게 이메일 발송
  - 예상 구현: SNS Topic에 이메일 구독 추가

- [ ] **Slack/Discord 통합**
  - Webhook을 통한 실시간 알림
  - Lambda에서 Webhook 호출

- [ ] **삭제 전 확인 메커니즘**
  - SNS 메시지에 확인 링크 포함
  - API Gateway + Lambda로 확인 UI 제공

### 중기 (3-6개월)

- [ ] **자동 복구 메커니즘**
  - 비용이 낮아지면 브랜치 자동 재생성
  - S3에 브랜치 설정 백업

- [ ] **태그 기반 세밀한 비용 추적**
  - Cost Explorer API 통합
  - 앱별 정확한 비용 모니터링

- [ ] **DynamoDB 삭제 이력**
  - 모든 삭제 작업 기록
  - 복구용 메타데이터 저장

### 장기 (6개월+)

- [ ] **AWS Budgets 옵션**
  - 사용자가 선택 가능하도록 변수 추가
  - 예측 기능 활용

- [ ] **다중 리전 동시 지원**
  - 여러 리전의 Amplify 앱 동시 모니터링
  - 리전별 임계값 설정

- [ ] **Terraform Module Registry 등록**
  - 공식 Terraform Registry에 퍼블리시
  - 버저닝 및 릴리스 관리

- [ ] **GUI 대시보드**
  - 웹 기반 모니터링 UI
  - 실시간 비용 차트

---

## 참고 자료

### AWS 문서
- [CloudWatch Billing Metrics](https://docs.aws.amazon.com/AmazonCloudWatch/latest/monitoring/monitor_estimated_charges_with_cloudwatch.html)
- [Amplify API Reference](https://docs.aws.amazon.com/amplify/latest/APIReference/Welcome.html)
- [Lambda Best Practices](https://docs.aws.amazon.com/lambda/latest/dg/best-practices.html)

### Terraform 문서
- [AWS Provider](https://registry.terraform.io/providers/hashicorp/aws/latest/docs)
- [Archive Provider](https://registry.terraform.io/providers/hashicorp/archive/latest/docs)

### 관련 프로젝트
- [terraform-aws-budgets](https://github.com/cloudposse/terraform-aws-budgets) - Cloud Posse
- [aws-lambda-billing-alerts](https://github.com/awslabs/aws-lambda-billing-alerts) - AWS Labs

---

## 기여자

이 모듈은 Claude Code와 함께 개발되었습니다.

**개발 기간:** 2025년 1월
**주요 이슈 해결:** 6개
**작성된 코드:** ~2,500 lines
**테스트 커버리지:** 수동 테스트 가이드 제공
