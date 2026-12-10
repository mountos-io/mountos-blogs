set -e; export HOME=/root
mkdir -p /var/tmp/src; cd /var/tmp/src
git clone -q --bare --single-branch --branch go1.27.4 https://github.com/golang/go.git go.git
git -C go.git update-ref refs/heads/pin HEAD
git -C go.git symbolic-ref HEAD refs/heads/pin
echo "go $(git -C go.git rev-parse HEAD) want=7b2881024c95a11ddb86663a616340aa3a88b67f"
