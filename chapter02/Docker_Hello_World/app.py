from flask import Flask
app = Flask(__name__)

@app.route('/')
def hello_world():
    return 'Hello, World!\n'

@app.route('/name/<name>')
@app.route('/<name>')  # the book: curl localhost:8080/[YOUR_NAME_HERE]
def hello_name(name):
    return 'Hello, {}\n'.format(name)

# Version 2.0 (chapter 2, "Local development"): uncomment the following lines
# to add the /datetime endpoint.
# from datetime import datetime
#
# @app.route('/datetime')
# def get_datetime():
#     now = datetime.now()
#     return now.strftime("%Y-%m-%d %H:%M:%S")

if __name__ == '__main__':
    app.run(debug=True, host='0.0.0.0', port=8080)
