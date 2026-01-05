# AWS Amplify App Circuit Breaker

AWS Amplify 앱의 비용이 설정된 임계값을 초과할 때 자동으로 브랜치를 삭제하여 과금을 중단하는 Terraform 모듈입니다.

[![Terraform](https://img.shields.io/badge/Terraform-%3E%3D1.0-623CE4?logo=terraform)](https://www.terraform.io/)
[![AWS](https://img.shields.io/badge/AWS-Amplify-FF9900?logo=amazonaws)](https://aws.amazon.com/amplify/)
[![Python](https://img.shields.io/badge/Python-3.12-3776AB?logo=python)](https://www.python.org/)

## 개요

이 모듈은 AWS Amplify 서비스의 비용을 모니터링하고, 비용이 지정된 임계값을 초과하면 자동으로 지정된 브랜치를 삭제하여 추가 과금을 방지합니다.

### 주요 기능

- **자동 비용 모니터링**: CloudWatch를 통해 Amplify 서비스 비용 추적
- **자동 브랜치 삭제**: 임계값 초과 시 지정된 브랜치 자동 삭제
- **유연한 설정**: 모니터링할 브랜치와 비용 임계값을 자유롭게 설정
- **상세한 로깅**: CloudWatch Logs를 통한 모든 작업 기록
- **안전한 권한 관리**: 최소 권한 원칙에 따른 IAM 정책

### 아키텍처

#### 기본 아키텍처 (Same Region)

```
┌─────────────────────────────────────────────────────────────┐
│                    CloudWatch Billing                        │
│              (AWS Amplify Service Costs)                     │
└──────────────────────┬──────────────────────────────────────┘
                       │ Cost > Threshold
                       ▼
┌─────────────────────────────────────────────────────────────┐
│              CloudWatch Metric Alarm                         │
└──────────────────────┬──────────────────────────────────────┘
                       │ Trigger
                       ▼
┌─────────────────────────────────────────────────────────────┐
│                   SNS Topic                                  │
└──────────────────────┬──────────────────────────────────────┘
                       │ Notify
                       ▼
┌─────────────────────────────────────────────────────────────┐
│            Lambda Function (Python)                          │
│         - Parse SNS Message                                  │
│         - Verify Alarm State                                 │
│         - Delete Amplify Branches                            │
│         - Log Results                                        │
└──────────────────────┬──────────────────────────────────────┘
                       │ API Call
                       ▼
┌─────────────────────────────────────────────────────────────┐
│              AWS Amplify API                                 │
│         amplify:DeleteBranch                                 │
└─────────────────────────────────────────────────────────────┘
```

#### Cross-Region 아키텍처

```
┌───────────────────────────────┐    ┌───────────────────────────────┐
│   us-east-1 (필수)            │    │   ap-northeast-2 (예시)       │
│   Circuit Breaker Resources   │    │   Amplify App Region          │
├───────────────────────────────┤    ├───────────────────────────────┤
│                               │    │                               │
│  CloudWatch Billing (Global)  │    │                               │
│           ↓                   │    │                               │
│  CloudWatch Alarm             │    │                               │
│           ↓                   │    │                               │
│  SNS Topic                    │    │                               │
│           ↓                   │    │                               │
│  Lambda Function  ────────────┼───→│  Amplify App                  │
│  (Cross-Region Call)          │    │    └─ Branch: dev             │
│                               │    │    └─ Branch: staging          │
│  CloudWatch Logs              │    │                               │
│                               │    │                               │
└───────────────────────────────┘    └───────────────────────────────┘
```

**특징:**
- CloudWatch Billing Alarm은 **us-east-1**에서만 작동 (AWS 제약)
- Amplify 앱은 **어떤 리전에든** 배포 가능
- Lambda가 Cross-Region API 호출로 브랜치 삭제
- 모든 리전의 Amplify 비용이 합산되어 모니터링됨

## 사전 준비사항

### 1. AWS 계정 설정

AWS Billing Alerts를 활성화해야 합니다:

1. [AWS Billing Console](https://console.aws.amazon.com/billing/)로 이동
2. **Billing Preferences** 선택
3. **Receive Billing Alerts** 체크박스 활성화
4. 저장

### 2. 필요한 도구

- [Terraform](https://www.terraform.io/downloads.html) >= 1.0
- [AWS CLI](https://aws.amazon.com/cli/) (선택사항, 테스트용)
- AWS 자격증명 (IAM 사용자 또는 역할)

### 3. AWS 권한

Terraform을 실행하는 사용자/역할에 다음 권한이 필요합니다:

- CloudWatch Alarms 생성/수정/삭제
- SNS Topics 생성/수정/삭제
- Lambda Functions 생성/수정/삭제
- IAM Roles 및 Policies 생성/수정/삭제
- CloudWatch Logs 생성/수정

## 사용 방법

### 기본 사용

```hcl
module "amplify_circuit_breaker" {
  source = "github.com/yourusername/aws-amplify-app-circuit-breaker"

  # AWS 설정
  aws_region = "us-east-1"  # Circuit Breaker resources (must be us-east-1)

  # Amplify 앱 정보
  amplify_app_id     = "d1a2b3c4d5e6f7"
  amplify_app_name   = "my-awesome-app"
  amplify_app_region = "us-east-1"  # Amplify 앱이 배포된 리전

  # 삭제할 브랜치 목록
  branch_names = [
    "dev",
    "staging",
    "feature-branch"
  ]

  # 비용 임계값 (USD)
  cost_threshold = 50

  # 태그
  tags = {
    Environment = "production"
    Project     = "cost-management"
  }
}
```

### Cross-Region 사용 (Amplify 앱이 다른 리전에 있을 때)

```hcl
module "amplify_circuit_breaker" {
  source = "github.com/yourusername/aws-amplify-app-circuit-breaker"

  # Circuit Breaker는 us-east-1 (필수)
  aws_region = "us-east-1"

  # Amplify 앱은 다른 리전 (예: 서울)
  amplify_app_id     = "d1a2b3c4d5e6f7"
  amplify_app_name   = "my-seoul-app"
  amplify_app_region = "ap-northeast-2"  # 서울 리전

  branch_names    = ["dev", "staging"]
  cost_threshold  = 50
}
```

### Amplify App ID 확인 방법

1. [AWS Amplify Console](https://console.aws.amazon.com/amplify/)로 이동
2. 앱 선택
3. **App settings** → **General** 선택
4. **App ARN**에서 마지막 부분이 App ID입니다
   - 예: `arn:aws:amplify:us-east-1:123456789012:apps/d1a2b3c4d5e6f7`
   - App ID: `d1a2b3c4d5e6f7`

## 입력 변수

| 변수 | 설명 | 타입 | 기본값 | 필수 |
|------|------|------|--------|------|
| `aws_region` | Circuit Breaker 리소스 리전 (us-east-1 필수) | `string` | `us-east-1` | 아니오 |
| `amplify_app_region` | Amplify 앱이 배포된 리전 | `string` | `us-east-1` | 아니오 |
| `amplify_app_id` | Amplify 앱 ID | `string` | - | **예** |
| `amplify_app_name` | Amplify 앱 이름 (태깅용) | `string` | - | **예** |
| `branch_names` | 삭제할 브랜치 목록 | `list(string)` | - | **예** |
| `cost_threshold` | 비용 임계값 (USD) | `number` | - | **예** |
| `alarm_evaluation_periods` | 알람 평가 기간 | `number` | `1` | 아니오 |
| `alarm_period` | 알람 측정 기간 (초) | `number` | `21600` (6시간) | 아니오 |
| `cloudwatch_log_retention_days` | 로그 보존 기간 | `number` | `7` | 아니오 |
| `lambda_timeout` | Lambda 타임아웃 (초) | `number` | `60` | 아니오 |
| `enable_alarm` | 알람 활성화 여부 | `bool` | `true` | 아니오 |
| `tags` | 공통 태그 | `map(string)` | `{}` | 아니오 |

## 출력 값

| 출력 | 설명 |
|------|------|
| `cloudwatch_alarm_arn` | CloudWatch 알람 ARN |
| `cloudwatch_alarm_name` | CloudWatch 알람 이름 |
| `sns_topic_arn` | SNS 토픽 ARN |
| `lambda_function_arn` | Lambda 함수 ARN |
| `lambda_function_name` | Lambda 함수 이름 |
| `lambda_log_group_name` | CloudWatch Log Group 이름 |

## 예시

### 예시 1: 기본 설정

```hcl
module "amplify_circuit_breaker" {
  source = "./path/to/module"

  aws_region       = "us-east-1"
  amplify_app_id   = "d1a2b3c4d5e6f7"
  amplify_app_name = "my-app"
  branch_names     = ["dev", "staging"]
  cost_threshold   = 50
}
```

### 예시 2: 커스텀 알람 설정

```hcl
module "amplify_circuit_breaker" {
  source = "./path/to/module"

  aws_region       = "us-east-1"
  amplify_app_id   = "d1a2b3c4d5e6f7"
  amplify_app_name = "my-app"
  branch_names     = ["dev"]
  cost_threshold   = 100

  # 2시간마다 체크, 2번 연속 임계값 초과 시 알람
  alarm_period             = 7200  # 2 hours
  alarm_evaluation_periods = 2

  # Lambda 설정
  lambda_timeout              = 120
  cloudwatch_log_retention_days = 14

  tags = {
    Team        = "DevOps"
    Environment = "production"
    CostCenter  = "engineering"
  }
}
```

### 예시 3: 테스트 모드

```hcl
module "amplify_circuit_breaker" {
  source = "./path/to/module"

  aws_region       = "us-east-1"
  amplify_app_id   = "d1a2b3c4d5e6f7"
  amplify_app_name = "test-app"
  branch_names     = ["test"]
  cost_threshold   = 1

  # 알람 비활성화 (테스트용)
  enable_alarm = false
}
```

완성된 예시는 [`examples/basic/`](./examples/basic/) 디렉토리를 참조하세요.

## 복구 메커니즘

브랜치가 삭제된 후 다시 복구하는 방법입니다.

### ⚠️ 복구 시 주의사항

브랜치를 삭제하면 다음 항목들이 **영구적으로 삭제**됩니다:
- 빌드 히스토리
- 환경 변수
- 빌드 설정 (커스텀 설정)
- 도메인 연결 설정
- 백엔드 환경 연결 (Auth, API 등)

Git 저장소의 브랜치는 그대로 유지되므로, 코드는 안전합니다.

### 방법 1: Terraform으로 복구

```hcl
resource "aws_amplify_branch" "restored_branch" {
  app_id      = "d1a2b3c4d5e6f7"
  branch_name = "dev"

  # 기본 설정
  enable_auto_build = true
  stage             = "DEVELOPMENT"

  # 프레임워크 (필요시)
  framework = "React"  # 또는 Next.js, Vue.js 등

  # 환경 변수 (이전 설정 수동 입력 필요)
  environment_variables = {
    ENV_VAR_1 = "value1"
    ENV_VAR_2 = "value2"
  }
}
```

### 방법 2: AWS CLI로 복구

```bash
# 기본 브랜치 재생성
aws amplify create-branch \
  --app-id d1a2b3c4d5e6f7 \
  --branch-name dev \
  --enable-auto-build

# 환경 변수 추가
aws amplify update-branch \
  --app-id d1a2b3c4d5e6f7 \
  --branch-name dev \
  --environment-variables ENV_VAR_1=value1,ENV_VAR_2=value2
```

### 방법 3: AWS Console로 복구

1. [Amplify Console](https://console.aws.amazon.com/amplify/)로 이동
2. 앱 선택
3. **Hosting** → **Connect branch** 클릭
4. Git 브랜치 선택 및 재연결
5. 빌드 설정 및 환경 변수 재설정

### 복구 체크리스트

- [ ] 브랜치 재생성
- [ ] 환경 변수 재설정
- [ ] 빌드 설정 확인 (amplify.yml)
- [ ] 도메인 연결 (필요시)
- [ ] 백엔드 환경 재연결 (Auth, API 등)
- [ ] 첫 빌드 실행 및 확인

### 복구 자동화 (향후 개선)

현재 버전에서는 수동 복구만 지원하지만, 다음과 같은 자동화를 추가할 수 있습니다:

1. **브랜치 설정 백업**: 삭제 전 S3에 설정 저장
2. **자동 복구 Lambda**: 비용이 낮아지면 자동 재생성
3. **설정 복원**: 백업된 설정을 자동으로 적용

## 비용 추적 제한사항

### 현재 구현

CloudWatch Billing Metrics는 **AWS 계정 전체의 Amplify 서비스 비용**을 추적합니다.

- **장점**: 구현이 간단하고 안정적
- **단점**: 특정 앱만의 비용을 구별할 수 없음

### 대안: 태그 기반 추적 (고급)

더 정확한 앱별 비용 추적을 원한다면, Cost Explorer API를 사용할 수 있습니다:

```python
import boto3

ce_client = boto3.client('ce')

# 특정 태그를 가진 리소스의 비용 조회
response = ce_client.get_cost_and_usage(
    TimePeriod={
        'Start': '2024-01-01',
        'End': '2024-01-31'
    },
    Granularity='DAILY',
    Filter={
        'Tags': {
            'Key': 'amplify:appId',
            'Values': ['d1a2b3c4d5e6f7']
        }
    },
    Metrics=['UnblendedCost']
)
```

이 방식을 사용하려면:
1. Amplify 리소스에 태그 추가
2. Cost Explorer API 권한 부여
3. Lambda 함수 로직 수정

## 테스트

### 로컬 테스트

Lambda 함수를 로컬에서 테스트:

```bash
# Python 환경 설정
cd lambda
pip install -r requirements.txt

# 환경 변수 설정
export AMPLIFY_APP_ID="d1a2b3c4d5e6f7"
export BRANCH_NAMES='["test-branch"]'

# 테스트 이벤트 생성
cat > test-event.json << EOF
{
  "Records": [
    {
      "Sns": {
        "Message": "{\"AlarmName\":\"test\",\"NewStateValue\":\"ALARM\",\"OldStateValue\":\"OK\",\"NewStateReason\":\"Testing circuit breaker\"}"
      }
    }
  ]
}
EOF

# Lambda 함수 테스트 (실제로 브랜치를 삭제하지 않도록 주의)
python -c "
import json
import handler
with open('test-event.json') as f:
    event = json.load(f)
result = handler.lambda_handler(event, None)
print(json.dumps(result, indent=2))
"
```

### AWS에서 테스트

Lambda 함수를 직접 호출:

```bash
# 테스트 이벤트로 Lambda 호출
aws lambda invoke \
  --function-name my-app-branch-deleter \
  --payload file://test-event.json \
  --cli-binary-format raw-in-base64-out \
  response.json

# 결과 확인
cat response.json | jq .
```

### 로그 확인

```bash
# Lambda 로그 실시간 조회
aws logs tail /aws/lambda/my-app-branch-deleter --follow

# 특정 시간 범위의 로그 조회
aws logs filter-log-events \
  --log-group-name /aws/lambda/my-app-branch-deleter \
  --start-time $(date -u -d '1 hour ago' +%s)000
```

## 문제 해결

### Billing Alerts가 활성화되지 않음

**오류:**
```
Error creating CloudWatch Metric Alarm: InvalidParameterValue:
The specified metric is not supported for alarms
```

**해결:**
1. AWS Console → Billing Preferences로 이동
2. "Receive Billing Alerts" 체크박스 활성화
3. 변경사항 저장 후 5-10분 대기

### Lambda 권한 오류

**오류:**
```
AccessDenied: User is not authorized to perform: amplify:DeleteBranch
```

**해결:**
1. IAM 정책이 올바르게 연결되었는지 확인
2. Lambda 실행 역할 확인:
   ```bash
   aws iam get-role --role-name my-app-lambda-execution-role
   ```
3. 정책 연결 확인:
   ```bash
   aws iam list-attached-role-policies --role-name my-app-lambda-execution-role
   ```

### 브랜치가 삭제되지 않음

**가능한 원인:**

1. **알람이 트리거되지 않음**
   - CloudWatch 콘솔에서 알람 상태 확인
   - 비용이 실제로 임계값을 초과했는지 확인

2. **브랜치가 존재하지 않음**
   - Lambda 로그에서 "Branch does not exist" 메시지 확인
   - Amplify 콘솔에서 브랜치 존재 여부 확인

3. **Lambda 함수 오류**
   - CloudWatch Logs에서 에러 로그 확인:
     ```bash
     aws logs tail /aws/lambda/function-name --follow
     ```

### Terraform 적용 오류

**오류:**
```
Error: error creating Lambda Function: InvalidParameterValueException:
The role defined for the function cannot be assumed by Lambda
```

**해결:**
IAM 역할이 생성된 후 Lambda가 생성되도록 대기 시간 추가:
```bash
terraform apply -refresh=true
```

## 보안 고려사항

### 최소 권한 원칙

이 모듈은 최소 권한 원칙을 따릅니다:

- Lambda는 특정 Amplify 앱의 브랜치만 삭제 가능
- CloudWatch Logs 쓰기 권한만 부여
- SNS는 특정 토픽에만 게시 가능

### 민감 정보 보호

- Amplify App ID는 민감 정보가 아니지만, 태그를 통해 노출 최소화
- 환경 변수는 Lambda에만 저장되며 암호화됨
- 로그에는 민감 정보가 포함되지 않도록 필터링됨

### 권장 사항

1. **Production 브랜치 보호**: `branch_names`에 production 브랜치 포함하지 않기
2. **알림 추가**: SNS 토픽에 이메일 구독 추가하여 삭제 시 알림 받기
3. **정기 검토**: 비용 임계값과 모니터링 대상 정기적으로 검토
4. **백업**: 중요한 환경 변수와 설정은 별도 백업

## 향후 개선 사항

- [ ] SNS 이메일/Slack 알림 추가
- [ ] 자동 복구 메커니즘 구현
- [ ] 태그 기반 세밀한 비용 추적
- [ ] DynamoDB에 삭제 이력 저장
- [ ] S3에 브랜치 설정 자동 백업
- [ ] 다중 리전 지원
- [ ] Cost Explorer API 통합

## 기여

기여를 환영합니다! Pull Request를 보내주세요.

## 라이선스

This project is licensed under the MIT License - see the [LICENSE](LICENSE) file for details.

## 지원

문제가 발생하면 [GitHub Issues](https://github.com/yourusername/aws-amplify-app-circuit-breaker/issues)에 제보해주세요.

## 참고 자료

- [AWS Amplify Documentation](https://docs.aws.amazon.com/amplify/)
- [CloudWatch Billing Metrics](https://docs.aws.amazon.com/AmazonCloudWatch/latest/monitoring/monitor_estimated_charges_with_cloudwatch.html)
- [AWS Lambda with Python](https://docs.aws.amazon.com/lambda/latest/dg/lambda-python.html)
- [Terraform AWS Provider](https://registry.terraform.io/providers/hashicorp/aws/latest/docs)
