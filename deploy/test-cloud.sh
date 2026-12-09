#!/bin/bash
# Rulează testele pe aplicația din cloud (IP-ul îl ia din mașina EC2 curentă).
#   ./deploy/test-cloud.sh
export PATH="$PATH:/c/Program Files/dotnet"
cd "$(dirname "$0")/.."
IP=$(./deploy/ec2.sh status | sed -n 's/.*IP public: *//p')
[ -z "$IP" ] && { echo "Nu există mașină EC2. Rulează ./deploy/ec2.sh up"; exit 1; }
export CLOUD_PROXY_URL="http://$IP:9000"
export CLOUD_BOOKAPI_URLS="http://$IP:5032,http://$IP:5033,http://$IP:5034"
echo "Testez cloud: $CLOUD_PROXY_URL"
dotnet test Tests/Tests.csproj --nologo --filter "FullyQualifiedName~Tests.Cloud" -v q --logger "console;verbosity=normal" 2>&1 | grep -E "^ +(Passed|Failed|Skipped) |^(Passed|Failed)!|error"
