#!/bin/bash

###############################################################################
# CloudWatch Alarm 수동 트리거 테스트 스크립트
#
# 이 스크립트는 CloudWatch 알람을 수동으로 ALARM 상태로 변경하여
# 전체 워크플로우(Alarm -> SNS -> Lambda -> Branch Delete)를 테스트합니다.
#
# 사용법:
#   ./test-alarm-trigger.sh <alarm-name>
#
# 예시:
#   ./test-alarm-trigger.sh my-app-cost-threshold-alarm
###############################################################################

set -e

# 색상 코드
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

# 함수: 메시지 출력
print_header() {
    echo -e "\n${BLUE}========================================${NC}"
    echo -e "${BLUE}$1${NC}"
    echo -e "${BLUE}========================================${NC}\n"
}

print_info() {
    echo -e "${BLUE}ℹ${NC}  $1"
}

print_success() {
    echo -e "${GREEN}✓${NC} $1"
}

print_warning() {
    echo -e "${YELLOW}⚠${NC}  $1"
}

print_error() {
    echo -e "${RED}✗${NC} $1"
}

# 인자 확인
if [ $# -eq 0 ]; then
    print_error "알람 이름을 입력해주세요"
    echo ""
    echo "사용법: $0 <alarm-name>"
    echo ""
    echo "예시:"
    echo "  $0 my-app-cost-threshold-alarm"
    echo ""
    echo "사용 가능한 알람 목록:"
    aws cloudwatch describe-alarms --query 'MetricAlarms[*].AlarmName' --output table 2>/dev/null || \
        print_error "AWS CLI가 설정되지 않았거나 권한이 없습니다"
    exit 1
fi

ALARM_NAME="$1"

print_header "CloudWatch Alarm 트리거 테스트"

# AWS CLI 확인
print_info "AWS CLI 확인 중..."
if ! command -v aws &> /dev/null; then
    print_error "AWS CLI가 설치되어 있지 않습니다"
    exit 1
fi
print_success "AWS CLI 확인 완료"

# 알람 존재 확인
print_info "알람 존재 여부 확인 중: $ALARM_NAME"
if ! aws cloudwatch describe-alarms --alarm-names "$ALARM_NAME" --query 'MetricAlarms[0].AlarmName' --output text 2>/dev/null | grep -q "$ALARM_NAME"; then
    print_error "알람을 찾을 수 없습니다: $ALARM_NAME"
    echo ""
    echo "사용 가능한 알람 목록:"
    aws cloudwatch describe-alarms --query 'MetricAlarms[*].AlarmName' --output table
    exit 1
fi
print_success "알람 확인 완료"

# 현재 알람 상태 확인
print_info "현재 알람 상태 확인 중..."
CURRENT_STATE=$(aws cloudwatch describe-alarms --alarm-names "$ALARM_NAME" --query 'MetricAlarms[0].StateValue' --output text)
print_info "현재 상태: $CURRENT_STATE"

# 알람과 연결된 Lambda 함수 확인
print_info "연결된 Lambda 함수 확인 중..."
SNS_TOPIC_ARN=$(aws cloudwatch describe-alarms --alarm-names "$ALARM_NAME" --query 'MetricAlarms[0].AlarmActions[0]' --output text)

if [ -z "$SNS_TOPIC_ARN" ] || [ "$SNS_TOPIC_ARN" == "None" ]; then
    print_error "알람에 SNS 토픽이 연결되어 있지 않습니다"
    exit 1
fi

print_success "SNS Topic: $SNS_TOPIC_ARN"

# SNS 구독 확인
SUBSCRIPTIONS=$(aws sns list-subscriptions-by-topic --topic-arn "$SNS_TOPIC_ARN" --query 'Subscriptions[?Protocol==`lambda`].Endpoint' --output text)

if [ -z "$SUBSCRIPTIONS" ]; then
    print_error "SNS 토픽에 Lambda 구독이 없습니다"
    exit 1
fi

print_success "Lambda 구독 확인 완료"
for sub in $SUBSCRIPTIONS; do
    LAMBDA_NAME=$(echo "$sub" | awk -F: '{print $NF}')
    print_info "  → $LAMBDA_NAME"
done

# 경고 메시지
print_warning "이 작업은 실제로 알람을 트리거하고 Lambda 함수를 실행합니다!"
print_warning "Lambda 함수가 실제로 Amplify 브랜치를 삭제할 수 있습니다!"
echo ""
read -p "계속하시겠습니까? (yes/no): " -r
echo ""

if [[ ! $REPLY =~ ^[Yy][Ee][Ss]$ ]]; then
    print_info "취소되었습니다"
    exit 0
fi

# 알람 상태를 ALARM으로 변경
print_header "알람 트리거 중..."

print_info "알람 상태를 ALARM으로 변경 중..."
aws cloudwatch set-alarm-state \
    --alarm-name "$ALARM_NAME" \
    --state-value ALARM \
    --state-reason "Manual test trigger from test-alarm-trigger.sh"

print_success "알람이 트리거되었습니다!"

# 대기
print_info "Lambda 함수 실행 대기 중 (5초)..."
sleep 5

# Lambda 로그 확인
print_header "Lambda 로그 확인"

for lambda_arn in $SUBSCRIPTIONS; do
    LAMBDA_NAME=$(echo "$lambda_arn" | awk -F: '{print $NF}')
    LOG_GROUP="/aws/lambda/$LAMBDA_NAME"

    print_info "로그 그룹: $LOG_GROUP"

    # 최근 로그 스트림 확인
    LATEST_STREAM=$(aws logs describe-log-streams \
        --log-group-name "$LOG_GROUP" \
        --order-by LastEventTime \
        --descending \
        --max-items 1 \
        --query 'logStreams[0].logStreamName' \
        --output text 2>/dev/null)

    if [ -n "$LATEST_STREAM" ] && [ "$LATEST_STREAM" != "None" ]; then
        print_info "최근 로그 스트림: $LATEST_STREAM"
        echo ""
        echo "----------------------------------------"
        echo "Lambda 실행 로그 (최근 20줄):"
        echo "----------------------------------------"

        aws logs get-log-events \
            --log-group-name "$LOG_GROUP" \
            --log-stream-name "$LATEST_STREAM" \
            --limit 20 \
            --query 'events[*].message' \
            --output text 2>/dev/null | tail -20

        echo "----------------------------------------"
    else
        print_warning "로그를 찾을 수 없습니다 (Lambda가 아직 실행되지 않았을 수 있습니다)"
    fi
done

# 알람 상태 복원 옵션
echo ""
print_header "알람 상태 복원"
read -p "알람 상태를 OK로 복원하시겠습니까? (yes/no): " -r
echo ""

if [[ $REPLY =~ ^[Yy][Ee][Ss]$ ]]; then
    print_info "알람 상태를 OK로 복원 중..."
    aws cloudwatch set-alarm-state \
        --alarm-name "$ALARM_NAME" \
        --state-value OK \
        --state-reason "Restored after manual test"
    print_success "알람 상태가 OK로 복원되었습니다"
fi

print_header "테스트 완료"

print_success "전체 워크플로우 테스트가 완료되었습니다"
echo ""
print_info "추가 확인 사항:"
echo "  1. AWS Amplify Console에서 브랜치가 삭제되었는지 확인"
echo "  2. CloudWatch Logs에서 Lambda 실행 로그 상세 확인"
echo ""
print_info "Lambda 로그 실시간 확인 명령어:"
for lambda_arn in $SUBSCRIPTIONS; do
    LAMBDA_NAME=$(echo "$lambda_arn" | awk -F: '{print $NF}')
    echo "  aws logs tail /aws/lambda/$LAMBDA_NAME --follow"
done
echo ""
