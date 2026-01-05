# Basic Example

이 예시는 AWS Amplify App Circuit Breaker 모듈의 기본 사용법을 보여줍니다.

## 사전 준비사항

1. **AWS Amplify 앱**: 이미 생성된 Amplify 앱이 필요합니다
2. **AWS 자격증명**: AWS CLI 또는 환경 변수로 설정
3. **Billing Alerts 활성화**:
   - AWS Console → Billing Dashboard → Billing Preferences
   - "Receive Billing Alerts" 체크박스 활성화

## 사용 방법

### 1. 설정 파일 생성

```bash
cp terraform.tfvars.example terraform.tfvars
```

### 2. 설정 값 입력

`terraform.tfvars` 파일을 편집하여 다음 값들을 입력하세요:

```hcl
amplify_app_id   = "your-app-id-here"      # Amplify 콘솔에서 확인
amplify_app_name = "my-app"                 # 앱의 이름
branch_names     = ["dev", "staging"]       # 삭제할 브랜치 목록
cost_threshold   = 50                       # 비용 임계값 (USD)
```

### 3. Terraform 초기화

```bash
terraform init
```

### 4. 계획 검토

```bash
terraform plan
```

### 5. 적용

```bash
terraform apply
```

## 생성되는 리소스

- CloudWatch Billing Alarm (Amplify 서비스 비용 모니터링)
- SNS Topic (알람 알림용)
- Lambda Function (브랜치 삭제 실행)
- IAM Role 및 Policy (Lambda 권한)
- CloudWatch Log Group (Lambda 로그)

## 주의사항

- **리전**: Billing metrics를 위해 `us-east-1` 리전을 사용해야 합니다
- **브랜치 선택**: `branch_names`에 production 브랜치를 포함하지 않도록 주의하세요
- **비용 추적**: CloudWatch는 AWS 계정 전체의 Amplify 서비스 비용을 추적합니다 (앱별 추적 불가)
- **복구**: 브랜치가 삭제되면 환경 변수와 빌드 설정이 초기화됩니다

## 테스트

실제 비용 알람을 기다리지 않고 테스트하려면:

```bash
# Lambda 함수를 직접 호출하여 테스트
aws lambda invoke \
  --function-name <lambda-function-name> \
  --cli-binary-format raw-in-base64-out \
  --payload file://test-event.json \
  response.json
```

`test-event.json` 예시:
```json
{
  "Records": [
    {
      "Sns": {
        "Message": "{\"AlarmName\":\"test\",\"NewStateValue\":\"ALARM\",\"NewStateReason\":\"Testing\"}"
      }
    }
  ]
}
```

## 리소스 정리

```bash
terraform destroy
```

## 문제 해결

### Billing alerts가 활성화되지 않음
```
Error: creating CloudWatch Metric Alarm: InvalidParameterValue
```
→ AWS Console에서 Billing Alerts를 활성화하세요

### Lambda 권한 오류
```
AccessDenied: User is not authorized to perform: amplify:DeleteBranch
```
→ IAM 정책이 올바르게 적용되었는지 확인하세요

### 로그 확인
```bash
aws logs tail /aws/lambda/<function-name> --follow
```
