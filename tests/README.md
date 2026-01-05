# 테스트 가이드

AWS Amplify App Circuit Breaker의 다양한 테스트 방법을 설명합니다.

## 📋 목차

1. [테스트 개요](#테스트-개요)
2. [로컬 테스트](#로컬-테스트)
3. [AWS Lambda 직접 테스트](#aws-lambda-직접-테스트)
4. [CloudWatch Alarm 테스트](#cloudwatch-alarm-테스트)
5. [End-to-End 테스트](#end-to-end-테스트)
6. [문제 해결](#문제-해결)

---

## 테스트 개요

Circuit Breaker의 전체 워크플로우:

```
CloudWatch Alarm (비용 임계값 초과)
    ↓
SNS Topic (알림 발송)
    ↓
Lambda Function (이벤트 수신)
    ↓
Amplify API (브랜치 삭제)
```

각 단계별로 테스트하는 방법을 제공합니다.

---

## 로컬 테스트

Lambda 함수를 로컬 환경에서 테스트합니다. **실제 AWS 리소스에 영향을 주지 않습니다.**

### 방법 1: Python 테스트 스크립트 사용 (권장)

```bash
# 테스트 디렉토리로 이동
cd tests

# 필요한 Python 패키지 설치
pip install boto3

# Dry-run 모드로 테스트 (브랜치를 실제로 삭제하지 않음)
python test-lambda-local.py --dry-run --app-id d1a2b3c4d5e6f7 --branches dev,staging

# 결과 예시:
# 🔹 DRY-RUN MODE: 실제로 브랜치를 삭제하지 않습니다
# 🔧 Amplify 클라이언트를 Mock으로 대체합니다
# 🧪 Lambda 함수 테스트 시작
# ...
# ✅ Lambda 함수 실행 완료
```

#### 주요 옵션

| 옵션 | 설명 | 기본값 |
|------|------|--------|
| `--app-id` | Amplify App ID | d1a2b3c4d5e6f7 |
| `--branches` | 삭제할 브랜치 (쉼표 구분) | dev,staging |
| `--dry-run` | Mock 모드 (실제 삭제 안 함) | true |
| `--live` | 실제 삭제 모드 ⚠️ | false |
| `--event` | 커스텀 이벤트 JSON 파일 | lambda-test-event.json |

### 방법 2: 수동으로 Lambda 함수 테스트

```bash
cd lambda

# 환경 변수 설정
export AMPLIFY_APP_ID="d1a2b3c4d5e6f7"
export BRANCH_NAMES='["dev","staging"]'

# Python으로 직접 실행
python3 << 'EOF'
import json
import handler

# 테스트 이벤트 로드
with open('../tests/lambda-test-event.json') as f:
    event = json.load(f)

# Lambda 함수 실행
result = handler.lambda_handler(event, None)
print(json.dumps(result, indent=2))
EOF
```

---

## AWS Lambda 직접 테스트

배포된 Lambda 함수를 AWS에서 직접 테스트합니다.

### 방법 1: AWS CLI로 테스트

```bash
# Lambda 함수 이름 확인
aws lambda list-functions --query 'Functions[?contains(FunctionName, `branch-deleter`)].FunctionName' --output table

# Lambda 함수 호출
aws lambda invoke \
  --function-name my-app-branch-deleter \
  --payload file://tests/lambda-test-event.json \
  --cli-binary-format raw-in-base64-out \
  response.json

# 결과 확인
cat response.json | jq .

# 로그 확인
aws logs tail /aws/lambda/my-app-branch-deleter --follow
```

### 방법 2: AWS Console에서 테스트

1. [AWS Lambda Console](https://console.aws.amazon.com/lambda/) 접속
2. 함수 선택: `<app-name>-branch-deleter`
3. **Test** 탭 선택
4. **Test event** 생성:
   - Event name: `test-alarm-event`
   - Event JSON: [tests/lambda-test-event.json](lambda-test-event.json) 내용 붙여넣기
5. **Test** 버튼 클릭
6. **Execution results** 확인

### 예상 결과

**성공 시:**
```json
{
  "statusCode": 200,
  "body": {
    "message": "Branch deletion process completed",
    "app_id": "d1a2b3c4d5e6f7",
    "results": [
      {
        "branch_name": "dev",
        "status": "deleted",
        "branch_arn": "arn:aws:amplify:..."
      }
    ]
  }
}
```

**브랜치가 없을 때:**
```json
{
  "results": [
    {
      "branch_name": "dev",
      "status": "skipped",
      "reason": "Branch does not exist"
    }
  ]
}
```

---

## CloudWatch Alarm 테스트

실제 알람을 수동으로 트리거하여 전체 워크플로우를 테스트합니다.

### 방법 1: 자동 스크립트 사용 (권장)

```bash
cd tests

# 스크립트 실행 권한 부여
chmod +x test-alarm-trigger.sh

# 알람 이름 확인
aws cloudwatch describe-alarms --query 'MetricAlarms[*].AlarmName' --output table

# 알람 트리거 테스트
./test-alarm-trigger.sh my-app-cost-threshold-alarm

# 스크립트는 다음을 자동으로 수행합니다:
# 1. 알람 존재 확인
# 2. 연결된 SNS/Lambda 확인
# 3. 알람을 ALARM 상태로 변경
# 4. Lambda 로그 확인
# 5. 알람 상태 복원 (선택)
```

### 방법 2: 수동으로 알람 트리거

```bash
# 1. 알람 이름 확인
ALARM_NAME="my-app-cost-threshold-alarm"

# 2. 현재 알람 상태 확인
aws cloudwatch describe-alarms --alarm-names $ALARM_NAME

# 3. 알람을 ALARM 상태로 변경
aws cloudwatch set-alarm-state \
  --alarm-name $ALARM_NAME \
  --state-value ALARM \
  --state-reason "Manual test trigger"

# 4. Lambda 로그 확인 (실시간)
aws logs tail /aws/lambda/<function-name> --follow

# 5. 알람 상태 복원
aws cloudwatch set-alarm-state \
  --alarm-name $ALARM_NAME \
  --state-value OK \
  --state-reason "Test complete"
```

### 방법 3: AWS Console에서 테스트

1. [CloudWatch Console](https://console.aws.amazon.com/cloudwatch/) 접속
2. **Alarms** → **All alarms** 선택
3. 알람 선택 (`<app-name>-cost-threshold-alarm`)
4. **Actions** → **Set alarm state** → **Alarm**
5. 이유 입력: "Manual test trigger"
6. **Set state** 클릭

**확인:**
- **SNS Topics** → 해당 토픽 → **Published messages** 확인
- **Lambda** → 함수 → **Monitor** → **Logs** 확인
- **Amplify Console** → 앱 → 브랜치 삭제 확인

---

## End-to-End 테스트

전체 시스템을 실제 비용 데이터로 테스트합니다.

### 시나리오 1: 낮은 임계값으로 실제 테스트

⚠️ **주의: 이 방법은 실제로 브랜치를 삭제합니다!**

```hcl
# terraform.tfvars
cost_threshold = 0.01  # 매우 낮은 임계값 ($0.01)

# 테스트용 브랜치만 포함
branch_names = ["test-branch-to-delete"]

# 알람 평가 기간 단축
alarm_period             = 300  # 5분
alarm_evaluation_periods = 1
```

**테스트 절차:**

1. **테스트 브랜치 생성**
   ```bash
   aws amplify create-branch \
     --app-id <app-id> \
     --branch-name test-branch-to-delete \
     --enable-auto-build
   ```

2. **Terraform 적용**
   ```bash
   terraform apply
   ```

3. **알람 트리거 대기**
   - 다음 billing 업데이트 주기까지 대기 (최대 6시간)
   - 또는 수동으로 알람 트리거

4. **결과 확인**
   ```bash
   # Lambda 로그 확인
   aws logs tail /aws/lambda/<function-name> --follow

   # 브랜치 삭제 확인
   aws amplify list-branches --app-id <app-id>
   ```

5. **정리**
   ```bash
   # 임계값을 원래대로 복원
   terraform apply -var="cost_threshold=50"
   ```

### 시나리오 2: Staging 환경으로 테스트

별도의 Amplify 앱을 사용하여 안전하게 테스트:

```hcl
module "amplify_circuit_breaker_test" {
  source = "../.."

  amplify_app_id   = "d1234567890abc"  # 테스트용 앱
  amplify_app_name = "test-app"
  branch_names     = ["test-branch"]
  cost_threshold   = 0.01
  enable_alarm     = true

  tags = {
    Environment = "test"
  }
}
```

---

## 문제 해결

### Lambda 함수가 실행되지 않음

**증상:**
- 알람이 트리거되지만 Lambda가 실행되지 않음

**확인 사항:**
```bash
# 1. SNS 구독 확인
aws sns list-subscriptions-by-topic --topic-arn <sns-topic-arn>

# 2. Lambda 권한 확인
aws lambda get-policy --function-name <function-name>

# 3. Lambda 함수 상태 확인
aws lambda get-function --function-name <function-name>
```

**해결:**
```bash
# SNS → Lambda 권한 재생성
terraform apply -replace="aws_lambda_permission.allow_sns_invoke"
```

### 브랜치가 삭제되지 않음

**증상:**
- Lambda는 실행되지만 브랜치가 삭제되지 않음

**로그 확인:**
```bash
aws logs filter-log-events \
  --log-group-name /aws/lambda/<function-name> \
  --filter-pattern "ERROR"
```

**일반적인 오류:**

1. **권한 오류**
   ```
   AccessDenied: User is not authorized to perform: amplify:DeleteBranch
   ```
   해결: IAM 정책 확인
   ```bash
   aws iam list-attached-role-policies --role-name <role-name>
   ```

2. **브랜치가 없음**
   ```
   NotFoundException: Branch does not exist
   ```
   해결: Amplify Console에서 브랜치 존재 확인

3. **App ID 오류**
   ```
   NotFoundException: App not found
   ```
   해결: `AMPLIFY_APP_ID` 환경 변수 확인

### 알람이 트리거되지 않음

**증상:**
- 비용이 임계값을 초과했지만 알람이 트리거되지 않음

**확인:**
```bash
# 알람 설정 확인
aws cloudwatch describe-alarms --alarm-names <alarm-name>

# 현재 메트릭 값 확인
aws cloudwatch get-metric-statistics \
  --namespace AWS/Billing \
  --metric-name EstimatedCharges \
  --dimensions Name=ServiceName,Value="AWS Amplify" Name=Currency,Value=USD \
  --start-time $(date -u -d '24 hours ago' +%Y-%m-%dT%H:%M:%S) \
  --end-time $(date -u +%Y-%m-%dT%H:%M:%S) \
  --period 21600 \
  --statistics Maximum
```

**해결:**
1. Billing alerts가 활성화되었는지 확인
2. 임계값이 너무 높지 않은지 확인
3. 평가 기간이 적절한지 확인

---

## 테스트 체크리스트

### 배포 전 테스트

- [ ] 로컬에서 Lambda 함수 dry-run 테스트
- [ ] Terraform plan 검토
- [ ] 브랜치 목록 재확인 (production 브랜치 제외)

### 배포 후 테스트

- [ ] Lambda 함수 직접 호출 테스트
- [ ] CloudWatch 알람 수동 트리거 테스트
- [ ] Lambda 로그 확인
- [ ] SNS 구독 확인
- [ ] IAM 권한 확인

### Production 배포 전

- [ ] Staging 환경에서 end-to-end 테스트
- [ ] 복구 절차 문서화
- [ ] 알림 설정 (SNS 이메일 구독)
- [ ] 모니터링 대시보드 구성

---

## 유용한 명령어 모음

```bash
# Lambda 로그 실시간 확인
aws logs tail /aws/lambda/<function-name> --follow

# 최근 Lambda 실행 기록
aws lambda get-function --function-name <function-name>

# 알람 상태 확인
aws cloudwatch describe-alarms --alarm-names <alarm-name>

# SNS 토픽 구독 목록
aws sns list-subscriptions-by-topic --topic-arn <sns-topic-arn>

# Amplify 브랜치 목록
aws amplify list-branches --app-id <app-id>

# Amplify 브랜치 상세 정보
aws amplify get-branch --app-id <app-id> --branch-name <branch-name>

# CloudWatch Logs 검색
aws logs filter-log-events \
  --log-group-name /aws/lambda/<function-name> \
  --start-time $(date -u -d '1 hour ago' +%s)000 \
  --filter-pattern "ALARM"
```

---

## 추가 리소스

- [AWS Lambda Testing Best Practices](https://docs.aws.amazon.com/lambda/latest/dg/testing-functions.html)
- [CloudWatch Alarms Testing](https://docs.aws.amazon.com/AmazonCloudWatch/latest/monitoring/ConsoleAlarms.html)
- [Amplify API Reference](https://docs.aws.amazon.com/amplify/latest/APIReference/Welcome.html)
